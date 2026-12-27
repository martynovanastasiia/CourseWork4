/* =====================================================================
   CourseWork4 | Stage 2 - RESET_DATA.sql
   Purpose : empties all DATA tables (hr, rec, audit) and keeps dictionaries (ref) and
             organisation structure (org). Use it to regenerate data from scratch.
   Safe to run when the tables are already empty.
   ===================================================================== */
USE HR_OLTP;
GO
SET NOCOUNT ON;
EXEC sys.sp_set_session_context @key = N'SkipRules', @value = 1;   -- triggers must not audit mass deletes
GO
IF OBJECTPROPERTY(OBJECT_ID(N'hr.Employee'), 'TableTemporalType') = 2
    ALTER TABLE hr.Employee SET (SYSTEM_VERSIONING = OFF);
GO
-- tables that nothing references: TRUNCATE (fast, resets identity)
TRUNCATE TABLE rec.Application;
TRUNCATE TABLE hr.EmployeeSkill;
TRUNCATE TABLE hr.DisciplinaryAction;
TRUNCATE TABLE hr.EmployeeTraining;
TRUNCATE TABLE hr.PerformanceReview;
TRUNCATE TABLE hr.Bonus;
TRUNCATE TABLE hr.Timesheet;
TRUNCATE TABLE hr.BusinessTrip;
TRUNCATE TABLE hr.SickLeave;
TRUNCATE TABLE hr.Vacation;
TRUNCATE TABLE hr.VacationEntitlement;
TRUNCATE TABLE hr.DepartmentHead;
TRUNCATE TABLE hr.SalaryHistory;
TRUNCATE TABLE hr.PositionHistory;
TRUNCATE TABLE hr.Contract;
TRUNCATE TABLE hr.Dependent;
TRUNCATE TABLE hr.EmployeeEducation;
TRUNCATE TABLE audit.AuditLog;
GO
-- referenced tables: DELETE, then reseed
DELETE FROM rec.Vacancy;
DELETE FROM rec.Candidate;
DELETE FROM hr.Training;
DELETE FROM hr.Employee;
GO
TRUNCATE TABLE hr.EmployeeHistory;
ALTER TABLE hr.Employee SET (SYSTEM_VERSIONING = ON (HISTORY_TABLE = hr.EmployeeHistory, DATA_CONSISTENCY_CHECK = OFF));
GO
IF EXISTS (SELECT 1 FROM sys.identity_columns WHERE object_id = OBJECT_ID(N'hr.Employee') AND last_value IS NOT NULL)   DBCC CHECKIDENT (N'hr.Employee',  RESEED, 0) WITH NO_INFOMSGS;
IF EXISTS (SELECT 1 FROM sys.identity_columns WHERE object_id = OBJECT_ID(N'hr.Training') AND last_value IS NOT NULL)   DBCC CHECKIDENT (N'hr.Training',  RESEED, 0) WITH NO_INFOMSGS;
IF EXISTS (SELECT 1 FROM sys.identity_columns WHERE object_id = OBJECT_ID(N'rec.Vacancy') AND last_value IS NOT NULL)   DBCC CHECKIDENT (N'rec.Vacancy',  RESEED, 0) WITH NO_INFOMSGS;
IF EXISTS (SELECT 1 FROM sys.identity_columns WHERE object_id = OBJECT_ID(N'rec.Candidate') AND last_value IS NOT NULL) DBCC CHECKIDENT (N'rec.Candidate', RESEED, 0) WITH NO_INFOMSGS;
GO
SELECT N'RESET done' AS Status, (SELECT COUNT(*) FROM hr.Employee) AS Employees, (SELECT COUNT(*) FROM org.Department) AS DepartmentsKept;
GO
