/* =====================================================================
   CourseWork4 | Variant 7 "HR Management" | Stage 1 - Physical design
   File    : CREATE_TRIGGERS.sql
   Purpose : Complex business rules that CHECK/UNIQUE cannot express,
             plus the audit trail. All triggers are set-based
             (correct for multi-row INSERT/UPDATE).
   Rules   : BR7  positions of one employee do not overlap
             BR8  salary periods do not overlap; CURRENT salary is inside grade range
             BR9  non-cancelled vacations of one employee do not overlap
             BR10 yearly vacation limit (entitlement, default 24 days) is not exceeded
             BR11 department head periods do not overlap
             BR12 audit of salary/position changes; AuditLog is append-only
             +    termination automatically closes open periods
   Bulk load: for data generation call once per session:
                EXEC sys.sp_set_session_context @key=N'SkipRules', @value=1;
              Validity is then verified by hr.usp_CheckBusinessRules.
   Errors  : THROW 50xxx (triggers run with XACT_ABORT ON, the statement is rolled back).
   ===================================================================== */
USE HR_OLTP;
GO

/* ---------------- BR7: PositionHistory ---------------- */
CREATE OR ALTER TRIGGER hr.TR_PositionHistory_Rules ON hr.PositionHistory
AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF CAST(SESSION_CONTEXT(N'SkipRules') AS INT) = 1 RETURN;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;

    IF EXISTS (SELECT 1 FROM inserted i
               JOIN hr.PositionHistory p ON p.EmployeeID = i.EmployeeID AND p.PositionHistoryID <> i.PositionHistoryID
               WHERE p.StartDate <= ISNULL(i.EndDate, '9999-12-31') AND ISNULL(p.EndDate, '9999-12-31') >= i.StartDate)
        THROW 50007, N'BR7: періоди посад одного працівника не можуть перетинатися.', 1;

    IF EXISTS (SELECT 1 FROM inserted i JOIN hr.Employee e ON e.EmployeeID = i.EmployeeID
               WHERE i.StartDate < e.HireDate OR (e.TerminationDate IS NOT NULL AND i.StartDate > e.TerminationDate))
        THROW 50007, N'BR7: призначення має починатися в період роботи працівника (не раніше прийому і не після звільнення).', 1;
END;
GO

/* ---------------- BR8: SalaryHistory ---------------- */
CREATE OR ALTER TRIGGER hr.TR_SalaryHistory_Rules ON hr.SalaryHistory
AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF CAST(SESSION_CONTEXT(N'SkipRules') AS INT) = 1 RETURN;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;

    IF EXISTS (SELECT 1 FROM inserted i
               JOIN hr.SalaryHistory s ON s.EmployeeID = i.EmployeeID AND s.SalaryHistoryID <> i.SalaryHistoryID
               WHERE s.EffectiveFrom <= ISNULL(i.EffectiveTo, '9999-12-31') AND ISNULL(s.EffectiveTo, '9999-12-31') >= i.EffectiveFrom)
        THROW 50008, N'BR8: періоди окладів одного працівника не можуть перетинатися.', 1;

    -- current salary must be inside the grade range of the position held at EffectiveFrom
    IF EXISTS (SELECT 1 FROM inserted i
               JOIN hr.PositionHistory ph ON ph.EmployeeID = i.EmployeeID AND ph.StartDate <= i.EffectiveFrom
                                         AND (ph.EndDate IS NULL OR ph.EndDate >= i.EffectiveFrom)
               JOIN org.Position p ON p.PositionID = ph.PositionID
               JOIN org.Grade g    ON g.GradeID = p.GradeID
               WHERE i.EffectiveTo IS NULL AND i.Salary NOT BETWEEN g.MinSalary AND g.MaxSalary)
        THROW 50008, N'BR8: поточний оклад виходить за межі вилки грейду посади.', 1;
END;
GO

/* ---------------- BR9, BR10: Vacation ---------------- */
CREATE OR ALTER TRIGGER hr.TR_Vacation_Rules ON hr.Vacation
AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF CAST(SESSION_CONTEXT(N'SkipRules') AS INT) = 1 RETURN;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;

    -- vacation must start during employment
    IF EXISTS (SELECT 1 FROM inserted i JOIN hr.Employee e ON e.EmployeeID = i.EmployeeID
               WHERE i.Status <> 'Cancelled'
                 AND (i.StartDate < e.HireDate OR (e.TerminationDate IS NOT NULL AND i.StartDate > e.TerminationDate)))
        THROW 50009, N'BR9: відпустка має починатися в період роботи працівника.', 1;

    -- BR9: no overlapping vacations
    IF EXISTS (SELECT 1 FROM inserted i
               JOIN hr.Vacation v ON v.EmployeeID = i.EmployeeID AND v.VacationID <> i.VacationID AND v.Status <> 'Cancelled'
               WHERE i.Status <> 'Cancelled' AND v.StartDate <= i.EndDate AND v.EndDate >= i.StartDate)
        THROW 50009, N'BR9: відпустки одного працівника не можуть перетинатися.', 1;

    -- BR10: yearly limit (sum of EntitledDays of limit-counted types; 24 days when no entitlement rows)
    IF EXISTS (
        SELECT 1
        FROM (SELECT DISTINCT EmployeeID, YEAR(StartDate) AS Yr FROM inserted WHERE Status <> 'Cancelled') a
        CROSS APPLY (SELECT ISNULL(SUM(v.Days), 0) AS UsedDays
                     FROM hr.Vacation v JOIN ref.VacationType t ON t.VacationTypeID = v.VacationTypeID AND t.CountsToAnnualLimit = 1
                     WHERE v.EmployeeID = a.EmployeeID AND YEAR(v.StartDate) = a.Yr AND v.Status <> 'Cancelled') u
        CROSS APPLY (SELECT ISNULL(SUM(e.EntitledDays), 24) AS LimitDays
                     FROM hr.VacationEntitlement e JOIN ref.VacationType t ON t.VacationTypeID = e.VacationTypeID AND t.CountsToAnnualLimit = 1
                     WHERE e.EmployeeID = a.EmployeeID AND e.EntitlementYear = a.Yr) l
        WHERE u.UsedDays > l.LimitDays)
        THROW 50010, N'BR10: перевищено річний ліміт днів відпустки.', 1;
END;
GO

/* ---------------- BR11: DepartmentHead ---------------- */
CREATE OR ALTER TRIGGER hr.TR_DepartmentHead_Rules ON hr.DepartmentHead
AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF CAST(SESSION_CONTEXT(N'SkipRules') AS INT) = 1 RETURN;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;

    IF EXISTS (SELECT 1 FROM inserted i
               JOIN hr.DepartmentHead h ON h.DepartmentID = i.DepartmentID AND h.DepartmentHeadID <> i.DepartmentHeadID
               WHERE h.StartDate <= ISNULL(i.EndDate, '9999-12-31') AND ISNULL(h.EndDate, '9999-12-31') >= i.StartDate)
        THROW 50011, N'BR11: у відділу не може бути двох керівників одночасно.', 1;
END;
GO

/* ---------------- Termination closes all open periods ---------------- */
CREATE OR ALTER TRIGGER hr.TR_Employee_Terminate ON hr.Employee
AFTER UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF CAST(SESSION_CONTEXT(N'SkipRules') AS INT) = 1 RETURN;
    IF NOT UPDATE(TerminationDate) RETURN;

    DECLARE @t TABLE (EmployeeID INT PRIMARY KEY, TerminationDate DATE NOT NULL);
    INSERT @t (EmployeeID, TerminationDate)
    SELECT i.EmployeeID, i.TerminationDate
    FROM inserted i JOIN deleted d ON d.EmployeeID = i.EmployeeID
    WHERE i.TerminationDate IS NOT NULL AND d.TerminationDate IS NULL;

    IF NOT EXISTS (SELECT 1 FROM @t) RETURN;

    UPDATE ph SET EndDate = t.TerminationDate
    FROM hr.PositionHistory ph JOIN @t t ON t.EmployeeID = ph.EmployeeID WHERE ph.EndDate IS NULL;

    UPDATE sh SET EffectiveTo = t.TerminationDate
    FROM hr.SalaryHistory sh JOIN @t t ON t.EmployeeID = sh.EmployeeID WHERE sh.EffectiveTo IS NULL;

    UPDATE dh SET EndDate = t.TerminationDate
    FROM hr.DepartmentHead dh JOIN @t t ON t.EmployeeID = dh.EmployeeID WHERE dh.EndDate IS NULL;

    UPDATE c SET EndDate = t.TerminationDate
    FROM hr.Contract c JOIN @t t ON t.EmployeeID = c.EmployeeID WHERE c.EndDate IS NULL OR c.EndDate > t.TerminationDate;
END;
GO

/* ---------------- BR12: audit of salary and position changes ---------------- */
CREATE OR ALTER TRIGGER hr.TR_SalaryHistory_Audit ON hr.SalaryHistory
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    SET NOCOUNT ON;
    IF CAST(SESSION_CONTEXT(N'SkipRules') AS INT) = 1 RETURN;
    INSERT audit.AuditLog (TableName, RecordID, Operation, OldValues, NewValues)
    SELECT N'hr.SalaryHistory',
           CAST(COALESCE(i.SalaryHistoryID, d.SalaryHistoryID) AS VARCHAR(40)),
           CASE WHEN i.SalaryHistoryID IS NOT NULL AND d.SalaryHistoryID IS NOT NULL THEN 'U'
                WHEN i.SalaryHistoryID IS NOT NULL THEN 'I' ELSE 'D' END,
           (SELECT d.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT i.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i FULL OUTER JOIN deleted d ON d.SalaryHistoryID = i.SalaryHistoryID;
END;
GO

CREATE OR ALTER TRIGGER hr.TR_PositionHistory_Audit ON hr.PositionHistory
AFTER INSERT, UPDATE, DELETE AS
BEGIN
    SET NOCOUNT ON;
    IF CAST(SESSION_CONTEXT(N'SkipRules') AS INT) = 1 RETURN;
    INSERT audit.AuditLog (TableName, RecordID, Operation, OldValues, NewValues)
    SELECT N'hr.PositionHistory',
           CAST(COALESCE(i.PositionHistoryID, d.PositionHistoryID) AS VARCHAR(40)),
           CASE WHEN i.PositionHistoryID IS NOT NULL AND d.PositionHistoryID IS NOT NULL THEN 'U'
                WHEN i.PositionHistoryID IS NOT NULL THEN 'I' ELSE 'D' END,
           (SELECT d.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           (SELECT i.* FOR JSON PATH, WITHOUT_ARRAY_WRAPPER)
    FROM inserted i FULL OUTER JOIN deleted d ON d.PositionHistoryID = i.PositionHistoryID;
END;
GO

/* AuditLog is append-only */
CREATE OR ALTER TRIGGER audit.TR_AuditLog_Immutable ON audit.AuditLog
INSTEAD OF UPDATE, DELETE AS
BEGIN
    SET NOCOUNT ON;
    THROW 50012, N'BR12: журнал аудиту доступний лише для додавання записів.', 1;
END;
GO

/* ---------- Verification (screenshot) ---------- */
SELECT OBJECT_SCHEMA_NAME(parent_id) + '.' + OBJECT_NAME(parent_id) AS TableName,
       name AS TriggerName, is_instead_of_trigger AS IsInsteadOf, is_disabled AS IsDisabled
FROM sys.triggers WHERE parent_class = 1 ORDER BY TableName, TriggerName;
GO
