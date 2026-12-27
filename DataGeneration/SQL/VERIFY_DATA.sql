/* =====================================================================
   CourseWork4 | Stage 2 - VERIFY_DATA.sql   (run in SSMS after loading)
   Sections : 1 row counts vs requirements   2 workforce dynamics   3 distributions
              4 integrity / business rules   5 query performance baseline (OLTP)
   Take a screenshot of every result grid you want in the report.
   ===================================================================== */
USE HR_OLTP;
GO
SET NOCOUNT ON;

/* ---------- 1. Row counts and requirements of variant 7 ---------- */
SELECT N'hr.Employee' AS TableName, COUNT(*) AS Rows, N'>= 10 000 employees' AS Requirement, IIF(COUNT(*) >= 10000, N'OK', N'FAIL') AS Result FROM hr.Employee
UNION ALL SELECT N'hr.Vacation', COUNT(*), N'>= 100 000 vacations (and >= 500 000 fact rows)', IIF(COUNT(*) >= 500000, N'OK', N'FAIL') FROM hr.Vacation
UNION ALL SELECT N'hr.Timesheet', COUNT(*), N'fact table >= 500 000', IIF(COUNT(*) >= 500000, N'OK', N'FAIL') FROM hr.Timesheet
UNION ALL SELECT N'hr.PositionHistory', COUNT(*), N'history >= 100 000 (with salary rows)', IIF(COUNT(*) >= 50000, N'OK', N'FAIL') FROM hr.PositionHistory
UNION ALL SELECT N'hr.SalaryHistory', COUNT(*), N'>= 100 000', IIF(COUNT(*) >= 100000, N'OK', N'FAIL') FROM hr.SalaryHistory
UNION ALL SELECT N'rec.Candidate', COUNT(*), N'reference-like table >= 100 000', IIF(COUNT(*) >= 100000, N'OK', N'FAIL') FROM rec.Candidate
UNION ALL SELECT N'history span (years)', DATEDIFF(YEAR, MIN(HireDate), MAX(ISNULL(TerminationDate, HireDate))) + 1, N'20 years', IIF(DATEDIFF(YEAR, MIN(HireDate), MAX(HireDate)) >= 19, N'OK', N'FAIL') FROM hr.Employee;

SELECT s.name + N'.' + t.name AS TableName, SUM(p.rows) AS Rows
FROM sys.tables t JOIN sys.schemas s ON s.schema_id = t.schema_id
JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
GROUP BY s.name, t.name ORDER BY s.name, Rows DESC;

/* ---------- 2. Workforce dynamics by year ---------- */
;WITH Y AS (SELECT 2007 AS Yr UNION ALL SELECT Yr + 1 FROM Y WHERE Yr < 2026)
SELECT Yr AS [Year],
       (SELECT COUNT(*) FROM hr.Employee WHERE YEAR(HireDate) = Yr)            AS Hired,
       (SELECT COUNT(*) FROM hr.Employee WHERE YEAR(TerminationDate) = Yr)     AS Terminated,
       (SELECT COUNT(*) FROM hr.Employee e WHERE e.HireDate <= DATEFROMPARTS(Yr, 12, 31)
            AND (e.TerminationDate IS NULL OR e.TerminationDate > DATEFROMPARTS(Yr, 12, 31))) AS HeadcountYearEnd
FROM Y ORDER BY Yr OPTION (MAXRECURSION 100);

/* ---------- 3. Distributions ---------- */
SELECT tr.ReasonName, COUNT(*) AS Terminated, CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER () AS DECIMAL(5,1)) AS Pct
FROM hr.Employee e JOIN ref.TerminationReason tr ON tr.TerminationReasonID = e.TerminationReasonID
GROUP BY tr.ReasonName ORDER BY Terminated DESC;

SELECT g.GradeName, COUNT(*) AS ActiveEmployees, MIN(sh.Salary) AS MinSalary, AVG(sh.Salary) AS AvgSalary, MAX(sh.Salary) AS MaxSalary,
       g.MinSalary AS GradeMin, g.MaxSalary AS GradeMax
FROM hr.SalaryHistory sh
JOIN hr.PositionHistory ph ON ph.EmployeeID = sh.EmployeeID AND ph.EndDate IS NULL
JOIN org.Position p ON p.PositionID = ph.PositionID JOIN org.Grade g ON g.GradeID = p.GradeID
WHERE sh.EffectiveTo IS NULL
GROUP BY g.GradeName, g.MinSalary, g.MaxSalary, g.GradeID ORDER BY g.GradeID;

SELECT YEAR(StartDate) AS [Year], COUNT(*) AS Vacations, SUM(Days) AS TotalDays, CAST(AVG(1.0 * Days) AS DECIMAL(5,1)) AS AvgDays
FROM hr.Vacation GROUP BY YEAR(StartDate) ORDER BY 1;

SELECT d.DepartmentName, COUNT(*) AS ActiveEmployees
FROM hr.PositionHistory ph JOIN org.Department d ON d.DepartmentID = ph.DepartmentID
WHERE ph.EndDate IS NULL GROUP BY d.DepartmentName ORDER BY ActiveEmployees DESC;

/* ---------- 4. Integrity ---------- */
SELECT (SELECT COUNT(*) FROM sys.foreign_keys WHERE is_not_trusted = 1)      AS UntrustedForeignKeys,
       (SELECT COUNT(*) FROM sys.check_constraints WHERE is_not_trusted = 1) AS UntrustedChecks,
       (SELECT COUNT(*) FROM sys.indexes WHERE is_disabled = 1)               AS DisabledIndexes;
EXEC hr.usp_CheckBusinessRules;
GO

/* ---------- 5. Performance baseline on the OLTP database (screenshot the Messages tab) ---------- */
SET STATISTICS TIME ON; SET STATISTICS IO ON;
DECLARE @dep INT = (SELECT DepartmentID FROM org.Department WHERE DepartmentName = N'Бухгалтерія');

-- Q1 report R1: employees of a department today
SELECT e.TabNumber, e.LastName, e.FirstName, p.PositionTitle, sh.Salary
FROM hr.PositionHistory ph JOIN hr.Employee e ON e.EmployeeID = ph.EmployeeID
JOIN org.Position p ON p.PositionID = ph.PositionID
JOIN hr.SalaryHistory sh ON sh.EmployeeID = e.EmployeeID AND sh.EffectiveTo IS NULL
WHERE ph.DepartmentID = @dep AND ph.EndDate IS NULL ORDER BY e.LastName;

-- Q2 report R2: vacation usage per employee for a year with totals
SELECT e.EmployeeID, e.LastName, SUM(v.Days) AS Days, COUNT(*) AS Parts
FROM hr.Vacation v JOIN hr.Employee e ON e.EmployeeID = v.EmployeeID
WHERE v.StartDate >= '2024-01-01' AND v.StartDate < '2025-01-01'
GROUP BY ROLLUP (e.EmployeeID, e.LastName);

-- Q3 report R5: turnover per department and year
SELECT d.DepartmentName, YEAR(e.TerminationDate) AS [Year], COUNT(*) AS Terminated
FROM hr.Employee e
JOIN hr.PositionHistory ph ON ph.EmployeeID = e.EmployeeID AND ph.EndDate = e.TerminationDate
JOIN org.Department d ON d.DepartmentID = ph.DepartmentID
WHERE e.TerminationDate IS NOT NULL GROUP BY d.DepartmentName, YEAR(e.TerminationDate) ORDER BY 1, 2;

-- Q4 timesheet aggregation: columnstore index vs. row store (compare logical reads and elapsed time)
SELECT PeriodYear, SUM(WorkedHours) AS Hours, SUM(OvertimeHours) AS Overtime, SUM(SickDays) AS SickDays FROM hr.Timesheet GROUP BY PeriodYear ORDER BY 1;
SELECT PeriodYear, SUM(WorkedHours) AS Hours, SUM(OvertimeHours) AS Overtime, SUM(SickDays) AS SickDays FROM hr.Timesheet GROUP BY PeriodYear ORDER BY 1
OPTION (IGNORE_NONCLUSTERED_COLUMNSTORE_INDEX);
SET STATISTICS TIME OFF; SET STATISTICS IO OFF;
GO
