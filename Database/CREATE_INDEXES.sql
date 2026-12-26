/* =====================================================================
   CourseWork4 | Variant 7 "HR Management" | Stage 1 - Physical design
   File    : CREATE_INDEXES.sql
   Purpose : Non-clustered, covering, filtered (incl. UNIQUE filtered
             = declarative business rules) and columnstore indexes.
             All indexes are placed on filegroup FG_INDEX.
   Run     : after CREATE_CONSTRAINTS.sql.
   Design  : indexes are derived from the 5 mandatory reports:
             R1 employees of a department      -> IX_PosHist_Dept_Current
             R2 vacation usage with totals      -> IX_Vacation_*
             R3 employee certificate (pos+sal)  -> IX_PosHist_Employee_Period, IX_SalHist_*
             R4 departments with heads          -> UX_DeptHead_Current
             R5 staff turnover analysis         -> IX_Employee_TermDate, IX_Employee_HireDate
   ===================================================================== */
USE HR_OLTP;
GO

/* ---------- Business rules enforced by UNIQUE FILTERED indexes ---------- */
-- exactly one current (open) assignment per employee
CREATE UNIQUE NONCLUSTERED INDEX UX_PosHist_Current ON hr.PositionHistory (EmployeeID)
    WHERE EndDate IS NULL ON FG_INDEX;
-- exactly one current salary per employee
CREATE UNIQUE NONCLUSTERED INDEX UX_SalHist_Current ON hr.SalaryHistory (EmployeeID)
    WHERE EffectiveTo IS NULL ON FG_INDEX;
-- exactly one current head per department
CREATE UNIQUE NONCLUSTERED INDEX UX_DeptHead_Current ON hr.DepartmentHead (DepartmentID)
    WHERE EndDate IS NULL ON FG_INDEX;
-- e-mail is unique when present
CREATE UNIQUE NONCLUSTERED INDEX UX_Employee_Email ON hr.Employee (Email)
    WHERE Email IS NOT NULL ON FG_INDEX;
GO

/* ---------- hr.Employee ---------- */
CREATE NONCLUSTERED INDEX IX_Employee_Name     ON hr.Employee (LastName, FirstName, MiddleName) INCLUDE (TabNumber, BirthDate) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Employee_HireDate ON hr.Employee (HireDate) INCLUDE (TerminationDate, Gender, BirthDate) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Employee_TermDate ON hr.Employee (TerminationDate) INCLUDE (TerminationReasonID, HireDate)
    WHERE TerminationDate IS NOT NULL ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Employee_City     ON hr.Employee (CityID) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Employee_TermReason ON hr.Employee (TerminationReasonID) WHERE TerminationReasonID IS NOT NULL ON FG_INDEX;

/* ---------- hr.PositionHistory ---------- */
CREATE NONCLUSTERED INDEX IX_PosHist_Employee_Period ON hr.PositionHistory (EmployeeID, StartDate)
    INCLUDE (EndDate, PositionID, DepartmentID) ON FG_INDEX;                       -- R3, overlap checks
CREATE NONCLUSTERED INDEX IX_PosHist_Dept_Current ON hr.PositionHistory (DepartmentID)
    INCLUDE (EmployeeID, PositionID, StartDate) WHERE EndDate IS NULL ON FG_INDEX;   -- R1
CREATE NONCLUSTERED INDEX IX_PosHist_Dept_Period ON hr.PositionHistory (DepartmentID, StartDate, EndDate)
    INCLUDE (EmployeeID, PositionID) ON FG_INDEX;                                    -- headcount / turnover per period
CREATE NONCLUSTERED INDEX IX_PosHist_Position ON hr.PositionHistory (PositionID) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_PosHist_Reason   ON hr.PositionHistory (ChangeReasonID) ON FG_INDEX;

/* ---------- hr.SalaryHistory ---------- */
CREATE NONCLUSTERED INDEX IX_SalHist_Employee_Period ON hr.SalaryHistory (EmployeeID, EffectiveFrom)
    INCLUDE (EffectiveTo, Salary) ON FG_INDEX;                                       -- R3
CREATE NONCLUSTERED INDEX IX_SalHist_Reason ON hr.SalaryHistory (ChangeReasonID) ON FG_INDEX;

/* ---------- hr.DepartmentHead ---------- */
CREATE NONCLUSTERED INDEX IX_DeptHead_Dept_Period ON hr.DepartmentHead (DepartmentID, StartDate) INCLUDE (EndDate, EmployeeID) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_DeptHead_Employee    ON hr.DepartmentHead (EmployeeID) ON FG_INDEX;

/* ---------- hr.Vacation (R2) ---------- */
CREATE NONCLUSTERED INDEX IX_Vacation_Employee_Start ON hr.Vacation (EmployeeID, StartDate)
    INCLUDE (EndDate, VacationTypeID, Days, Status) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Vacation_Start ON hr.Vacation (StartDate)
    INCLUDE (EmployeeID, EndDate, VacationTypeID, Days, Status) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Vacation_Type ON hr.Vacation (VacationTypeID) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Entitlement_Year ON hr.VacationEntitlement (EntitlementYear, VacationTypeID) INCLUDE (EmployeeID, EntitledDays) ON FG_INDEX;

/* ---------- other hr tables: FK support + typical filters ---------- */
CREATE NONCLUSTERED INDEX IX_Contract_Employee  ON hr.Contract (EmployeeID) INCLUDE (ContractTypeID, StartDate, EndDate) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_EmpEdu_Employee    ON hr.EmployeeEducation (EmployeeID) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Dependent_Employee ON hr.Dependent (EmployeeID) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Sick_Employee      ON hr.SickLeave (EmployeeID, StartDate) INCLUDE (EndDate, Days) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Trip_Employee      ON hr.BusinessTrip (EmployeeID, StartDate) INCLUDE (EndDate, Cost) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Trip_City          ON hr.BusinessTrip (DestinationCityID) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Bonus_Employee     ON hr.Bonus (EmployeeID, BonusDate) INCLUDE (Amount, BonusTypeID) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Bonus_Date         ON hr.Bonus (BonusDate) INCLUDE (Amount, BonusTypeID) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Review_Reviewer    ON hr.PerformanceReview (ReviewerEmployeeID) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_EmpTrain_Employee  ON hr.EmployeeTraining (EmployeeID) INCLUDE (TrainingID, StartDate, Result) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Disc_Employee      ON hr.DisciplinaryAction (EmployeeID, ActionDate) INCLUDE (DisciplinaryTypeID) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_EmpSkill_Skill     ON hr.EmployeeSkill (SkillID) INCLUDE (SkillLevel) ON FG_INDEX;

/* ---------- org / rec ---------- */
CREATE NONCLUSTERED INDEX IX_Department_Parent  ON org.Department (ParentDepartmentID) INCLUDE (DepartmentName) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Department_Office  ON org.Department (OfficeID) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Position_Grade     ON org.Position (GradeID) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Vacancy_Position   ON rec.Vacancy (PositionID, DepartmentID) INCLUDE (OpenDate, CloseDate, Status) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Application_Candidate ON rec.Application (CandidateID) ON FG_INDEX;
CREATE NONCLUSTERED INDEX IX_Application_Employee  ON rec.Application (HiredEmployeeID) WHERE HiredEmployeeID IS NOT NULL ON FG_INDEX;

/* ---------- audit ---------- */
CREATE NONCLUSTERED INDEX IX_Audit_Table_Record ON audit.AuditLog (TableName, RecordID, ChangedAt) ON FG_INDEX;

/* ---------- Columnstore for analytics on the biggest table ---------- */
CREATE NONCLUSTERED COLUMNSTORE INDEX NCCI_Timesheet ON hr.Timesheet
    (EmployeeID, PeriodYear, PeriodMonth, PlannedWorkDays, WorkedDays, WorkedHours,
     OvertimeHours, VacationDays, SickDays, TripDays, AbsentDays) ON FG_INDEX;
GO

/* ---------- Verification (screenshot) ---------- */
SELECT s.name + '.' + t.name AS TableName, i.name AS IndexName, i.type_desc AS IndexType,
       i.is_unique AS IsUnique, i.has_filter AS IsFiltered, fg.name AS FileGroup
FROM sys.indexes i
JOIN sys.tables t  ON t.object_id = i.object_id
JOIN sys.schemas s ON s.schema_id = t.schema_id
JOIN sys.data_spaces fg ON fg.data_space_id = i.data_space_id
WHERE i.type > 0 AND i.is_primary_key = 0 AND i.is_unique_constraint = 0
ORDER BY TableName, IndexName;

SELECT COUNT(*) AS NonPkIndexes FROM sys.indexes
WHERE object_id IN (SELECT object_id FROM sys.tables) AND type > 0 AND is_primary_key = 0 AND is_unique_constraint = 0;
GO
