/* =====================================================================
   CourseWork4 | Variant 7 "HR Management" | Stage 1 - Physical design
   File    : CREATE_PROCEDURES.sql
   Purpose : Business operations as stored procedures + helper functions.
             Every procedure is transactional and nesting-safe
             (starts its own transaction only if none is active).
   Objects : hr.usp_HireEmployee        hr.fn_GetTenure
             hr.usp_ChangeSalary        hr.fn_GetVacationBalance
             hr.usp_TransferEmployee    hr.fn_EmployeeCard (inline TVF, report R3)
             hr.usp_TerminateEmployee   hr.usp_GenerateEntitlements
             hr.usp_GrantVacation       hr.usp_CheckBusinessRules
             hr.usp_AssignDepartmentHead
   Errors  : THROW 501xx (see messages).
   ===================================================================== */
USE HR_OLTP;
GO

/* ============================ FUNCTIONS ============================ */

-- Length of service in years (capped by termination date)
CREATE OR ALTER FUNCTION hr.fn_GetTenure (@EmployeeID INT, @AsOf DATE)
RETURNS DECIMAL(6,2)
AS
BEGIN
    RETURN (SELECT CAST(DATEDIFF(DAY, e.HireDate,
                        CASE WHEN e.TerminationDate IS NOT NULL AND e.TerminationDate < @AsOf THEN e.TerminationDate ELSE @AsOf END) / 365.25 AS DECIMAL(6,2))
            FROM hr.Employee e
            WHERE e.EmployeeID = @EmployeeID AND e.HireDate <= @AsOf);
END;
GO

-- Remaining vacation days for a year (entitlement, or 24 days by default, minus non-cancelled limit-counted vacations)
CREATE OR ALTER FUNCTION hr.fn_GetVacationBalance (@EmployeeID INT, @Year SMALLINT)
RETURNS INT
AS
BEGIN
    DECLARE @ent INT, @used INT;
    SELECT @ent = SUM(e.EntitledDays)
    FROM hr.VacationEntitlement e JOIN ref.VacationType t ON t.VacationTypeID = e.VacationTypeID AND t.CountsToAnnualLimit = 1
    WHERE e.EmployeeID = @EmployeeID AND e.EntitlementYear = @Year;

    SELECT @used = SUM(v.Days)
    FROM hr.Vacation v JOIN ref.VacationType t ON t.VacationTypeID = v.VacationTypeID AND t.CountsToAnnualLimit = 1
    WHERE v.EmployeeID = @EmployeeID AND YEAR(v.StartDate) = @Year AND v.Status <> 'Cancelled';

    RETURN ISNULL(@ent, 24) - ISNULL(@used, 0);
END;
GO

-- Employee certificate as of a date: position, department, salary, tenure (data source for report R3)
CREATE OR ALTER FUNCTION hr.fn_EmployeeCard (@EmployeeID INT, @AsOf DATE)
RETURNS TABLE
AS
RETURN
SELECT e.EmployeeID, e.TabNumber,
       CONCAT(e.LastName, N' ', e.FirstName, N' ', e.MiddleName) AS FullName,
       e.BirthDate, e.HireDate, e.TerminationDate,
       d.DepartmentName, p.PositionTitle, g.GradeName, s.Salary,
       CAST(DATEDIFF(DAY, e.HireDate,
            CASE WHEN e.TerminationDate IS NOT NULL AND e.TerminationDate < @AsOf THEN e.TerminationDate ELSE @AsOf END) / 365.25 AS DECIMAL(6,2)) AS TenureYears,
       @AsOf AS AsOfDate
FROM hr.Employee e
OUTER APPLY (SELECT TOP (1) ph.PositionID, ph.DepartmentID FROM hr.PositionHistory ph
             WHERE ph.EmployeeID = e.EmployeeID AND ph.StartDate <= @AsOf AND (ph.EndDate IS NULL OR ph.EndDate >= @AsOf)
             ORDER BY ph.StartDate DESC) cur
LEFT JOIN org.Department d ON d.DepartmentID = cur.DepartmentID
LEFT JOIN org.Position   p ON p.PositionID   = cur.PositionID
LEFT JOIN org.Grade      g ON g.GradeID      = p.GradeID
OUTER APPLY (SELECT TOP (1) sh.Salary FROM hr.SalaryHistory sh
             WHERE sh.EmployeeID = e.EmployeeID AND sh.EffectiveFrom <= @AsOf AND (sh.EffectiveTo IS NULL OR sh.EffectiveTo >= @AsOf)
             ORDER BY sh.EffectiveFrom DESC) s
WHERE e.EmployeeID = @EmployeeID;
GO

/* ============================ PROCEDURES ============================ */

-- Hire: Employee + Contract + first assignment + first salary + vacation entitlement for the hire year
CREATE OR ALTER PROCEDURE hr.usp_HireEmployee
    @TabNumber VARCHAR(10), @LastName NVARCHAR(60), @FirstName NVARCHAR(60), @MiddleName NVARCHAR(60) = NULL,
    @BirthDate DATE, @Gender CHAR(1), @TaxID CHAR(10), @HireDate DATE,
    @PositionID INT, @DepartmentID INT, @Salary DECIMAL(12,2),
    @OrderNumber VARCHAR(20) = NULL, @ContractTypeID TINYINT = NULL,
    @CityID INT = NULL, @Email VARCHAR(120) = NULL, @Phone VARCHAR(20) = NULL,
    @NewEmployeeID INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @own BIT = IIF(@@TRANCOUNT = 0, 1, 0);
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM org.Position WHERE PositionID = @PositionID)     THROW 50101, N'Посаду не знайдено.', 1;
        IF NOT EXISTS (SELECT 1 FROM org.Department WHERE DepartmentID = @DepartmentID AND (ClosedDate IS NULL OR ClosedDate >= @HireDate))
            THROW 50102, N'Відділ не знайдено або він закритий на дату прийому.', 1;

        DECLARE @ReasonID TINYINT = (SELECT TOP (1) ChangeReasonID FROM ref.ChangeReason WHERE Category = 'Hire' ORDER BY ChangeReasonID);
        DECLARE @AnnualTypeID TINYINT = (SELECT TOP (1) VacationTypeID FROM ref.VacationType WHERE CountsToAnnualLimit = 1 AND IsPaid = 1 ORDER BY VacationTypeID);
        IF @ContractTypeID IS NULL SET @ContractTypeID = (SELECT TOP (1) ContractTypeID FROM ref.ContractType WHERE IsFixedTerm = 0 ORDER BY ContractTypeID);

        IF @own = 1 BEGIN TRAN;

        INSERT hr.Employee (TabNumber, LastName, FirstName, MiddleName, BirthDate, Gender, TaxID, CityID, Email, Phone, HireDate)
        VALUES (@TabNumber, @LastName, @FirstName, @MiddleName, @BirthDate, @Gender, @TaxID, @CityID, @Email, @Phone, @HireDate);
        SET @NewEmployeeID = CAST(SCOPE_IDENTITY() AS INT);

        INSERT hr.Contract (EmployeeID, ContractTypeID, ContractNo, StartDate)
        VALUES (@NewEmployeeID, @ContractTypeID, LEFT(CONCAT('C', @TabNumber, '-', YEAR(@HireDate)), 20), @HireDate);

        INSERT hr.PositionHistory (EmployeeID, PositionID, DepartmentID, StartDate, OrderNumber, ChangeReasonID)
        VALUES (@NewEmployeeID, @PositionID, @DepartmentID, @HireDate, @OrderNumber, @ReasonID);

        INSERT hr.SalaryHistory (EmployeeID, EffectiveFrom, Salary, ChangeReasonID, OrderNumber)
        VALUES (@NewEmployeeID, @HireDate, @Salary, @ReasonID, @OrderNumber);

        INSERT hr.VacationEntitlement (EmployeeID, EntitlementYear, VacationTypeID, EntitledDays)
        VALUES (@NewEmployeeID, YEAR(@HireDate), @AnnualTypeID, 24);

        IF @own = 1 COMMIT;
    END TRY
    BEGIN CATCH
        IF @own = 1 AND XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- Salary change: closes the current salary period, opens a new one
CREATE OR ALTER PROCEDURE hr.usp_ChangeSalary
    @EmployeeID INT, @NewSalary DECIMAL(12,2), @EffectiveDate DATE,
    @ChangeReasonID TINYINT = NULL, @OrderNumber VARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @own BIT = IIF(@@TRANCOUNT = 0, 1, 0);
    BEGIN TRY
        DECLARE @CurID INT, @CurFrom DATE;
        SELECT @CurID = SalaryHistoryID, @CurFrom = EffectiveFrom
        FROM hr.SalaryHistory WHERE EmployeeID = @EmployeeID AND EffectiveTo IS NULL;

        IF @CurID IS NULL            THROW 50111, N'У працівника немає поточного окладу (звільнений або не існує).', 1;
        IF @EffectiveDate <= @CurFrom THROW 50112, N'Дата нового окладу має бути пізнішою за початок поточного.', 1;
        IF @ChangeReasonID IS NULL
            SET @ChangeReasonID = (SELECT TOP (1) ChangeReasonID FROM ref.ChangeReason WHERE Category = 'SalaryChange' ORDER BY ChangeReasonID);

        IF @own = 1 BEGIN TRAN;
        UPDATE hr.SalaryHistory SET EffectiveTo = DATEADD(DAY, -1, @EffectiveDate) WHERE SalaryHistoryID = @CurID;
        INSERT hr.SalaryHistory (EmployeeID, EffectiveFrom, Salary, ChangeReasonID, OrderNumber)
        VALUES (@EmployeeID, @EffectiveDate, @NewSalary, @ChangeReasonID, @OrderNumber);
        IF @own = 1 COMMIT;
    END TRY
    BEGIN CATCH
        IF @own = 1 AND XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- Transfer / promotion / demotion; reason is derived from grades when not given
CREATE OR ALTER PROCEDURE hr.usp_TransferEmployee
    @EmployeeID INT, @NewPositionID INT, @NewDepartmentID INT, @EffectiveDate DATE,
    @NewSalary DECIMAL(12,2) = NULL, @ChangeReasonID TINYINT = NULL, @OrderNumber VARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @own BIT = IIF(@@TRANCOUNT = 0, 1, 0);
    BEGIN TRY
        DECLARE @CurID INT, @CurStart DATE, @CurPos INT, @CurDept INT;
        SELECT @CurID = PositionHistoryID, @CurStart = StartDate, @CurPos = PositionID, @CurDept = DepartmentID
        FROM hr.PositionHistory WHERE EmployeeID = @EmployeeID AND EndDate IS NULL;

        IF @CurID IS NULL THROW 50121, N'У працівника немає поточного призначення (звільнений або не існує).', 1;
        IF @EffectiveDate <= @CurStart THROW 50122, N'Дата переведення має бути пізнішою за початок поточного призначення.', 1;
        IF @NewPositionID = @CurPos AND @NewDepartmentID = @CurDept THROW 50123, N'Нове призначення збігається з поточним.', 1;
        IF NOT EXISTS (SELECT 1 FROM org.Department WHERE DepartmentID = @NewDepartmentID AND (ClosedDate IS NULL OR ClosedDate >= @EffectiveDate))
            THROW 50102, N'Відділ не знайдено або він закритий на дату переведення.', 1;

        IF @ChangeReasonID IS NULL
        BEGIN
            DECLARE @OldGrade TINYINT = (SELECT GradeID FROM org.Position WHERE PositionID = @CurPos);
            DECLARE @NewGrade TINYINT = (SELECT GradeID FROM org.Position WHERE PositionID = @NewPositionID);
            IF @NewGrade IS NULL THROW 50101, N'Посаду не знайдено.', 1;
            DECLARE @Cat VARCHAR(20) = CASE WHEN @NewGrade > @OldGrade THEN 'Promotion' WHEN @NewGrade < @OldGrade THEN 'Demotion' ELSE 'Transfer' END;
            SET @ChangeReasonID = (SELECT TOP (1) ChangeReasonID FROM ref.ChangeReason WHERE Category = @Cat ORDER BY ChangeReasonID);
        END;

        IF @own = 1 BEGIN TRAN;

        UPDATE hr.PositionHistory SET EndDate = DATEADD(DAY, -1, @EffectiveDate) WHERE PositionHistoryID = @CurID;
        INSERT hr.PositionHistory (EmployeeID, PositionID, DepartmentID, StartDate, OrderNumber, ChangeReasonID)
        VALUES (@EmployeeID, @NewPositionID, @NewDepartmentID, @EffectiveDate, @OrderNumber, @ChangeReasonID);

        -- a head who leaves the department stops being its head
        UPDATE hr.DepartmentHead SET EndDate = DATEADD(DAY, -1, @EffectiveDate)
        WHERE EmployeeID = @EmployeeID AND EndDate IS NULL AND DepartmentID <> @NewDepartmentID;

        IF @NewSalary IS NOT NULL
            EXEC hr.usp_ChangeSalary @EmployeeID = @EmployeeID, @NewSalary = @NewSalary, @EffectiveDate = @EffectiveDate,
                                     @ChangeReasonID = @ChangeReasonID, @OrderNumber = @OrderNumber;

        IF @own = 1 COMMIT;
    END TRY
    BEGIN CATCH
        IF @own = 1 AND XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- Termination: sets date and reason; trigger TR_Employee_Terminate closes open periods
CREATE OR ALTER PROCEDURE hr.usp_TerminateEmployee
    @EmployeeID INT, @TerminationDate DATE, @TerminationReasonID TINYINT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @own BIT = IIF(@@TRANCOUNT = 0, 1, 0);
    BEGIN TRY
        DECLARE @Hire DATE, @Term DATE;
        SELECT @Hire = HireDate, @Term = TerminationDate FROM hr.Employee WHERE EmployeeID = @EmployeeID;

        IF @Hire IS NULL                 THROW 50131, N'Працівника не знайдено.', 1;
        IF @Term IS NOT NULL             THROW 50132, N'Працівника вже звільнено.', 1;
        IF @TerminationDate < @Hire      THROW 50133, N'Дата звільнення раніше за дату прийому.', 1;
        IF EXISTS (SELECT 1 FROM hr.PositionHistory WHERE EmployeeID = @EmployeeID AND StartDate > @TerminationDate)
           OR EXISTS (SELECT 1 FROM hr.SalaryHistory WHERE EmployeeID = @EmployeeID AND EffectiveFrom > @TerminationDate)
            THROW 50134, N'Є призначення або оклади з датою після звільнення.', 1;

        IF @own = 1 BEGIN TRAN;

        -- cancel vacations that start after termination
        UPDATE hr.Vacation SET Status = 'Cancelled'
        WHERE EmployeeID = @EmployeeID AND StartDate > @TerminationDate AND Status <> 'Cancelled';

        UPDATE hr.Employee SET TerminationDate = @TerminationDate, TerminationReasonID = @TerminationReasonID
        WHERE EmployeeID = @EmployeeID;

        IF @own = 1 COMMIT;
    END TRY
    BEGIN CATCH
        IF @own = 1 AND XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- Grant a vacation (limit and overlaps are enforced by TR_Vacation_Rules; friendly pre-check here)
CREATE OR ALTER PROCEDURE hr.usp_GrantVacation
    @EmployeeID INT, @VacationTypeID TINYINT, @StartDate DATE, @EndDate DATE,
    @OrderNumber VARCHAR(20) = NULL, @NewVacationID INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @own BIT = IIF(@@TRANCOUNT = 0, 1, 0);
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM hr.Employee WHERE EmployeeID = @EmployeeID AND TerminationDate IS NULL)
            THROW 50141, N'Працівника не знайдено або його звільнено.', 1;
        IF @EndDate < @StartDate THROW 50142, N'Дата закінчення раніше за дату початку.', 1;

        DECLARE @counts BIT = (SELECT CountsToAnnualLimit FROM ref.VacationType WHERE VacationTypeID = @VacationTypeID);
        IF @counts IS NULL THROW 50143, N'Тип відпустки не знайдено.', 1;
        IF @counts = 1 AND YEAR(@StartDate) = YEAR(@EndDate)
           AND hr.fn_GetVacationBalance(@EmployeeID, YEAR(@StartDate)) < DATEDIFF(DAY, @StartDate, @EndDate) + 1
            THROW 50010, N'BR10: недостатньо днів відпустки у залишку за рік.', 1;

        IF @own = 1 BEGIN TRAN;
        INSERT hr.Vacation (EmployeeID, VacationTypeID, StartDate, EndDate, OrderNumber, OrderDate, Status)
        VALUES (@EmployeeID, @VacationTypeID, @StartDate, @EndDate, @OrderNumber, CAST(SYSDATETIME() AS DATE), 'Approved');
        SET @NewVacationID = CAST(SCOPE_IDENTITY() AS INT);
        IF @own = 1 COMMIT;
    END TRY
    BEGIN CATCH
        IF @own = 1 AND XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- Appoint a department head: closes the previous head and opens a new period
CREATE OR ALTER PROCEDURE hr.usp_AssignDepartmentHead
    @DepartmentID INT, @EmployeeID INT, @StartDate DATE
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @own BIT = IIF(@@TRANCOUNT = 0, 1, 0);
    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM hr.Employee WHERE EmployeeID = @EmployeeID AND TerminationDate IS NULL)
            THROW 50151, N'Працівника не знайдено або його звільнено.', 1;
        IF NOT EXISTS (SELECT 1 FROM hr.PositionHistory WHERE EmployeeID = @EmployeeID AND DepartmentID = @DepartmentID AND EndDate IS NULL)
            THROW 50152, N'Керівником може бути лише працівник цього відділу.', 1;
        IF EXISTS (SELECT 1 FROM hr.DepartmentHead WHERE DepartmentID = @DepartmentID AND EndDate IS NULL AND StartDate >= @StartDate)
            THROW 50153, N'Дата призначення має бути пізнішою за початок поточного керівника.', 1;

        IF @own = 1 BEGIN TRAN;
        UPDATE hr.DepartmentHead SET EndDate = DATEADD(DAY, -1, @StartDate) WHERE DepartmentID = @DepartmentID AND EndDate IS NULL;
        INSERT hr.DepartmentHead (DepartmentID, EmployeeID, StartDate) VALUES (@DepartmentID, @EmployeeID, @StartDate);
        IF @own = 1 COMMIT;
    END TRY
    BEGIN CATCH
        IF @own = 1 AND XACT_STATE() <> 0 ROLLBACK;
        THROW;
    END CATCH
END;
GO

-- Yearly entitlement (24 days of the annual paid vacation) for all employees working at any time in @Year
CREATE OR ALTER PROCEDURE hr.usp_GenerateEntitlements @Year SMALLINT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @AnnualTypeID TINYINT = (SELECT TOP (1) VacationTypeID FROM ref.VacationType WHERE CountsToAnnualLimit = 1 AND IsPaid = 1 ORDER BY VacationTypeID);
    INSERT hr.VacationEntitlement (EmployeeID, EntitlementYear, VacationTypeID, EntitledDays)
    SELECT e.EmployeeID, @Year, @AnnualTypeID, 24
    FROM hr.Employee e
    WHERE YEAR(e.HireDate) <= @Year AND (e.TerminationDate IS NULL OR YEAR(e.TerminationDate) >= @Year)
      AND NOT EXISTS (SELECT 1 FROM hr.VacationEntitlement x
                      WHERE x.EmployeeID = e.EmployeeID AND x.EntitlementYear = @Year AND x.VacationTypeID = @AnnualTypeID);
    SELECT @@ROWCOUNT AS RowsInserted;
END;
GO

-- Data validation after bulk load: returns the number of violations per rule (all must be 0)
CREATE OR ALTER PROCEDURE hr.usp_CheckBusinessRules
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @r TABLE (RuleCode VARCHAR(10), Description NVARCHAR(200), Violations INT);

    INSERT @r SELECT 'BR7', N'Перетин періодів посад', COUNT(*)
    FROM hr.PositionHistory a JOIN hr.PositionHistory b ON a.EmployeeID = b.EmployeeID AND a.PositionHistoryID < b.PositionHistoryID
     AND a.StartDate <= ISNULL(b.EndDate, '9999-12-31') AND ISNULL(a.EndDate, '9999-12-31') >= b.StartDate;

    INSERT @r SELECT 'BR8a', N'Перетин періодів окладів', COUNT(*)
    FROM hr.SalaryHistory a JOIN hr.SalaryHistory b ON a.EmployeeID = b.EmployeeID AND a.SalaryHistoryID < b.SalaryHistoryID
     AND a.EffectiveFrom <= ISNULL(b.EffectiveTo, '9999-12-31') AND ISNULL(a.EffectiveTo, '9999-12-31') >= b.EffectiveFrom;

    INSERT @r SELECT 'BR8b', N'Поточний оклад поза вилкою грейду', COUNT(*)
    FROM hr.SalaryHistory s
    JOIN hr.PositionHistory ph ON ph.EmployeeID = s.EmployeeID AND ph.StartDate <= s.EffectiveFrom AND (ph.EndDate IS NULL OR ph.EndDate >= s.EffectiveFrom)
    JOIN org.Position p ON p.PositionID = ph.PositionID JOIN org.Grade g ON g.GradeID = p.GradeID
    WHERE s.EffectiveTo IS NULL AND s.Salary NOT BETWEEN g.MinSalary AND g.MaxSalary;

    INSERT @r SELECT 'BR9', N'Перетин відпусток', COUNT(*)
    FROM hr.Vacation a JOIN hr.Vacation b ON a.EmployeeID = b.EmployeeID AND a.VacationID < b.VacationID
     AND a.Status <> 'Cancelled' AND b.Status <> 'Cancelled' AND a.StartDate <= b.EndDate AND a.EndDate >= b.StartDate;

    INSERT @r SELECT 'BR10', N'Перевищення річного ліміту відпусток', COUNT(*)
    FROM (SELECT v.EmployeeID, YEAR(v.StartDate) AS Yr, SUM(v.Days) AS Used
          FROM hr.Vacation v JOIN ref.VacationType t ON t.VacationTypeID = v.VacationTypeID AND t.CountsToAnnualLimit = 1
          WHERE v.Status <> 'Cancelled' GROUP BY v.EmployeeID, YEAR(v.StartDate)) u
    OUTER APPLY (SELECT SUM(e.EntitledDays) AS Lim FROM hr.VacationEntitlement e
                 JOIN ref.VacationType t ON t.VacationTypeID = e.VacationTypeID AND t.CountsToAnnualLimit = 1
                 WHERE e.EmployeeID = u.EmployeeID AND e.EntitlementYear = u.Yr) l
    WHERE u.Used > ISNULL(l.Lim, 24);

    INSERT @r SELECT 'BR11', N'Перетин періодів керівників відділу', COUNT(*)
    FROM hr.DepartmentHead a JOIN hr.DepartmentHead b ON a.DepartmentID = b.DepartmentID AND a.DepartmentHeadID < b.DepartmentHeadID
     AND a.StartDate <= ISNULL(b.EndDate, '9999-12-31') AND ISNULL(a.EndDate, '9999-12-31') >= b.StartDate;

    INSERT @r SELECT 'DQ1', N'Працюючий без поточної посади', COUNT(*)
    FROM hr.Employee e WHERE e.TerminationDate IS NULL
      AND NOT EXISTS (SELECT 1 FROM hr.PositionHistory p WHERE p.EmployeeID = e.EmployeeID AND p.EndDate IS NULL);

    INSERT @r SELECT 'DQ2', N'Працюючий без поточного окладу', COUNT(*)
    FROM hr.Employee e WHERE e.TerminationDate IS NULL
      AND NOT EXISTS (SELECT 1 FROM hr.SalaryHistory s WHERE s.EmployeeID = e.EmployeeID AND s.EffectiveTo IS NULL);

    INSERT @r SELECT 'DQ3', N'Звільнений з відкритими періодами посад/окладів', COUNT(*)
    FROM hr.Employee e WHERE e.TerminationDate IS NOT NULL
      AND (EXISTS (SELECT 1 FROM hr.PositionHistory p WHERE p.EmployeeID = e.EmployeeID AND p.EndDate IS NULL)
        OR EXISTS (SELECT 1 FROM hr.SalaryHistory s WHERE s.EmployeeID = e.EmployeeID AND s.EffectiveTo IS NULL));

    INSERT @r SELECT 'DQ4', N'Перше призначення не збігається з датою прийому', COUNT(*)
    FROM hr.Employee e WHERE NOT EXISTS (SELECT 1 FROM hr.PositionHistory p WHERE p.EmployeeID = e.EmployeeID AND p.StartDate = e.HireDate);

    INSERT @r SELECT 'DQ5', N'Відпустка поза періодом роботи', COUNT(*)
    FROM hr.Vacation v JOIN hr.Employee e ON e.EmployeeID = v.EmployeeID
    WHERE v.Status <> 'Cancelled' AND (v.StartDate < e.HireDate OR (e.TerminationDate IS NOT NULL AND v.StartDate > e.TerminationDate));

    SELECT RuleCode, Description, Violations, CASE WHEN Violations = 0 THEN N'OK' ELSE N'ПОРУШЕННЯ' END AS Result
    FROM @r ORDER BY RuleCode;
END;
GO

/* ---------- Verification (screenshot) ---------- */
SELECT OBJECT_SCHEMA_NAME(object_id) + '.' + name AS ObjectName, type_desc AS ObjectType
FROM sys.objects
WHERE type IN ('P','FN','IF','TF') AND OBJECT_SCHEMA_NAME(object_id) = 'hr'
ORDER BY type_desc, name;
GO
