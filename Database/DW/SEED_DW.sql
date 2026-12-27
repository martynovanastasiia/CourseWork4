/* =====================================================================
   CourseWork4 | Variant 7 "HR Management" | Stage 3 - Data Warehouse
   File    : DW/SEED_DW.sql
   Purpose : static content of the warehouse
             1) "unknown" members (key -1) in every dimension  -> facts never lose a row
             2) DimEventType (5 HR event types)
             3) DimDate: calendar 2006-01-01 .. 2027-12-31 with Ukrainian names and holidays from HR_OLTP.ref.Holiday
             4) initial watermarks for incremental loading
   Run     : once, after CREATE_DW_TABLES.sql. Needs HR_OLTP on the same instance (holidays).
   Encoding: UTF-8 with BOM.
   ===================================================================== */
USE HR_DW;
GO
SET NOCOUNT ON;
IF EXISTS (SELECT 1 FROM fact.FactVacation) OR EXISTS (SELECT 1 FROM fact.FactEmployeeEvent)
   OR EXISTS (SELECT 1 FROM fact.FactWorkforceMonthly) OR EXISTS (SELECT 1 FROM fact.FactCompensationYearly)
BEGIN
    RAISERROR(N'Facts are already loaded - seed script stopped.', 16, 1);
    SET NOEXEC ON;
END
GO

/* re-runnable: remove the static rows of a previous (possibly partial) run */
DELETE FROM dim.DimDate;
DELETE FROM dim.DimEventType;
DELETE FROM etl.Watermark;
DELETE FROM dim.DimEmployee         WHERE EmployeeKey = -1;
DELETE FROM dim.DimDepartment       WHERE DepartmentKey = -1;
DELETE FROM dim.DimPosition         WHERE PositionKey = -1;
DELETE FROM dim.DimVacationType     WHERE VacationTypeID = -1;
DELETE FROM dim.DimTerminationReason WHERE TerminationReasonKey = -1;
GO

/* ---------- 1. unknown members ---------- */
SET IDENTITY_INSERT dim.DimDepartment ON;
INSERT dim.DimDepartment (DepartmentKey, DepartmentID, DepartmentName, DepartmentLevel, ParentDepartmentName, DivisionName, IsActive, HashDiff, LoadID)
VALUES (-1, -1, N'Невідомо', 0, NULL, N'Невідомо', 1, 0x00, 0);
SET IDENTITY_INSERT dim.DimDepartment OFF;

SET IDENTITY_INSERT dim.DimPosition ON;
INSERT dim.DimPosition (PositionKey, PositionID, PositionTitle, GradeNo, GradeName, PositionCategory, SeniorityLevel, IsManagerial, HashDiff, LoadID)
VALUES (-1, -1, N'Невідомо', 0, N'Невідомо', N'Невідомо', N'Невідомо', 0, 0x00, 0);
SET IDENTITY_INSERT dim.DimPosition OFF;

SET IDENTITY_INSERT dim.DimVacationType ON;
INSERT dim.DimVacationType (VacationTypeKey, VacationTypeID, TypeName, VacationGroup, IsPaid, CountsToAnnualLimit, HashDiff, LoadID)
VALUES (-1, -1, N'Невідомо', N'Невідомо', 0, 0, 0x00, 0);
SET IDENTITY_INSERT dim.DimVacationType OFF;

SET IDENTITY_INSERT dim.DimTerminationReason ON;
INSERT dim.DimTerminationReason (TerminationReasonKey, TerminationReasonID, ReasonName, IsVoluntary, ReasonGroup, HashDiff, LoadID)
VALUES (-1, -1, N'Не застосовується', 0, N'Не застосовується', 0x00, 0);
SET IDENTITY_INSERT dim.DimTerminationReason OFF;

SET IDENTITY_INSERT dim.DimEmployee ON;
INSERT dim.DimEmployee (EmployeeKey, EmployeeID, FullName, HashDiff, ValidFrom, ValidTo, IsCurrent, VersionNo, LoadID)
VALUES (-1, -1, N'Невідомо', 0x00, '19000101', '99991231', 1, 1, 0);
SET IDENTITY_INSERT dim.DimEmployee OFF;

/* ---------- 2. event types ---------- */
INSERT dim.DimEventType (EventTypeKey, EventTypeCode, EventTypeName, EventGroup) VALUES
 (-1, 'UNKNOWN',     N'Невідомо',         N'Невідомо'),
 ( 1, 'HIRE',        N'Прийом на роботу', N'Надходження'),
 ( 2, 'TRANSFER',    N'Переведення',      N'Внутрішній рух'),
 ( 3, 'PROMOTION',   N'Підвищення',       N'Внутрішній рух'),
 ( 4, 'DEMOTION',    N'Пониження',        N'Внутрішній рух'),
 ( 5, 'TERMINATION', N'Звільнення',       N'Вибуття');

/* ---------- 3. calendar ---------- */
INSERT dim.DimDate (DateKey, FullDate, DayOfMonth, DayOfWeekNum, DayNameUA, WeekOfYear, MonthNum, MonthNameUA, QuarterNum, QuarterName, [Year],
                    YearQuarterName, YearMonthNum, YearMonthName, SeasonUA, IsWeekend, IsHoliday, HolidayName, IsWorkingDay, FirstDayOfMonth, LastDayOfMonth, IsMonthEnd)
VALUES (-1, '19000101', 0, 0, N'Невідомо', 0, 0, N'Невідомо', 0, N'Q0', 1900, N'Невідомо', 190001, N'Невідомо', N'Невідомо', 0, 0, NULL, 0, '19000101', '19000131', 0),
       (99991231, '99991231', 31, 0, N'Не закінчено', 0, 12, N'Не закінчено', 4, N'Q4', 9999, N'Не закінчено', 999912, N'Не закінчено', N'Відкрито', 0, 0, NULL, 0, '99991201', '99991231', 1);

;WITH N AS (
    SELECT TOP (DATEDIFF(DAY, '20060101', '20271231') + 1) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS n
    FROM sys.all_objects a CROSS JOIN sys.all_objects b),
D AS (SELECT DATEADD(DAY, n, CAST('20060101' AS DATE)) AS d FROM N)
INSERT dim.DimDate (DateKey, FullDate, DayOfMonth, DayOfWeekNum, DayNameUA, WeekOfYear, MonthNum, MonthNameUA, QuarterNum, QuarterName, [Year],
                    YearQuarterName, YearMonthNum, YearMonthName, SeasonUA, IsWeekend, IsHoliday, HolidayName, IsWorkingDay, FirstDayOfMonth, LastDayOfMonth, IsMonthEnd)
SELECT YEAR(D.d) * 10000 + MONTH(D.d) * 100 + DAY(D.d), D.d, DAY(D.d), w.dow,
       CHOOSE(w.dow, N'Понеділок', N'Вівторок', N'Середа', N'Четвер', N'П''ятниця', N'Субота', N'Неділя'),
       DATEPART(ISO_WEEK, D.d), MONTH(D.d), m.mname, DATEPART(QUARTER, D.d), CONCAT(N'Q', DATEPART(QUARTER, D.d)), YEAR(D.d),
       CONCAT(YEAR(D.d), N' Q', DATEPART(QUARTER, D.d)), YEAR(D.d) * 100 + MONTH(D.d), CONCAT(m.mname, N' ', YEAR(D.d)),
       CHOOSE(MONTH(D.d), N'Зима', N'Зима', N'Весна', N'Весна', N'Весна', N'Літо', N'Літо', N'Літо', N'Осінь', N'Осінь', N'Осінь', N'Зима'),
       IIF(w.dow >= 6, 1, 0), IIF(h.HolidayDate IS NOT NULL, 1, 0), h.HolidayName, IIF(w.dow < 6 AND h.HolidayDate IS NULL, 1, 0),
       DATEFROMPARTS(YEAR(D.d), MONTH(D.d), 1), EOMONTH(D.d), IIF(D.d = EOMONTH(D.d), 1, 0)
FROM D
CROSS APPLY (SELECT DATEDIFF(DAY, '19000101', D.d) % 7 + 1 AS dow) w            -- 1900-01-01 was a Monday: ISO weekday, independent of DATEFIRST
CROSS APPLY (SELECT CHOOSE(MONTH(D.d), N'Січень', N'Лютий', N'Березень', N'Квітень', N'Травень', N'Червень',
                           N'Липень', N'Серпень', N'Вересень', N'Жовтень', N'Листопад', N'Грудень') AS mname) m
LEFT JOIN HR_OLTP.ref.Holiday h ON h.HolidayDate = D.d;

/* ---------- 4. watermarks ---------- */
INSERT etl.Watermark (TableName) VALUES
 (N'dim.DimEmployee'), (N'fact.FactVacation'), (N'fact.FactEmployeeEvent'), (N'fact.FactWorkforceMonthly'), (N'fact.FactCompensationYearly');
GO
SET NOEXEC OFF;
GO

/* ---------- Verification (screenshot) ---------- */
SELECT N'dim.DimDate' AS TableName, COUNT(*) AS Rows, MIN(CASE WHEN DateKey > 0 AND DateKey < 99991231 THEN FullDate END) AS FromDate,
       MAX(CASE WHEN DateKey > 0 AND DateKey < 99991231 THEN FullDate END) AS ToDate FROM dim.DimDate
UNION ALL SELECT N'dim.DimEventType', COUNT(*), NULL, NULL FROM dim.DimEventType
UNION ALL SELECT N'unknown members (key = -1)', (SELECT COUNT(*) FROM dim.DimEmployee WHERE EmployeeKey = -1) + (SELECT COUNT(*) FROM dim.DimDepartment WHERE DepartmentKey = -1)
       + (SELECT COUNT(*) FROM dim.DimPosition WHERE PositionKey = -1) + (SELECT COUNT(*) FROM dim.DimVacationType WHERE VacationTypeKey = -1)
       + (SELECT COUNT(*) FROM dim.DimTerminationReason WHERE TerminationReasonKey = -1), NULL, NULL
UNION ALL SELECT N'etl.Watermark', COUNT(*), NULL, NULL FROM etl.Watermark;

SELECT [Year], SUM(CAST(IsWorkingDay AS INT)) AS WorkingDays, SUM(CAST(IsHoliday AS INT)) AS Holidays, SUM(CAST(IsWeekend AS INT)) AS WeekendDays
FROM dim.DimDate WHERE DateKey > 0 AND DateKey < 99991231 GROUP BY [Year] ORDER BY [Year];

SELECT TOP (8) DateKey, FullDate, DayNameUA, MonthNameUA, HolidayName FROM dim.DimDate WHERE IsHoliday = 1 AND [Year] = 2024 ORDER BY FullDate;
GO
