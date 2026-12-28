/* =====================================================================
   CourseWork4 | Variant 7 "HR Management" | Stage 3 - ETL, package 01
   File    : DW/CREATE_DW_MERGE_PROCEDURES.sql
   Purpose : (1) staging HashDiff becomes nullable (the hash is calculated here, not in SSIS)
             (2) usp_StartRun treats ParentLoadID = 0 as "no parent"
             (3) etl.usp_MergeDimensions: loads the four SCD Type 1 dimensions from staging
                 (DimDepartment, DimPosition, DimVacationType, DimTerminationReason)
                 using HashDiff to detect real changes; writes row counts to etl.TableAudit.
   Run     : after CREATE_DW_PROCEDURES.sql, before running SSIS package 01.
   Encoding: UTF-8 with BOM.
   ===================================================================== */
USE HR_DW;
GO
ALTER TABLE stg.Department        ALTER COLUMN HashDiff VARBINARY(32) NULL;
ALTER TABLE stg.Position          ALTER COLUMN HashDiff VARBINARY(32) NULL;
ALTER TABLE stg.VacationType      ALTER COLUMN HashDiff VARBINARY(32) NULL;
ALTER TABLE stg.TerminationReason ALTER COLUMN HashDiff VARBINARY(32) NULL;
ALTER TABLE stg.Employee          ALTER COLUMN HashDiff VARBINARY(32) NULL;
GO

CREATE OR ALTER PROCEDURE etl.usp_StartRun
    @PackageName NVARCHAR(200), @ParentLoadID INT = NULL, @LoadID INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT etl.LoadRun (ParentLoadID, PackageName, StartTime, Status, ExecutedBy, MachineName)
    VALUES (NULLIF(@ParentLoadID, 0), @PackageName, SYSDATETIME(), 'Running', SUSER_SNAME(), HOST_NAME());
    SET @LoadID = CAST(SCOPE_IDENTITY() AS INT);
END;
GO

CREATE OR ALTER PROCEDURE etl.usp_MergeDimensions
    @LoadID INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @act TABLE (act NVARCHAR(10));
    DECLARE @read BIGINT, @ins BIGINT, @upd BIGINT, @rej BIGINT;

    BEGIN TRAN;

    /* ---------------- DimDepartment ---------------- */
    UPDATE stg.Department SET HashDiff = HASHBYTES('SHA2_256', CONCAT(DepartmentName, N'|', DepartmentLevel, N'|', ParentDepartmentName, N'|', DivisionName, N'|',
            OfficeName, N'|', CityName, N'|', RegionName, N'|', CostCenterCode, N'|', CONVERT(NVARCHAR(10), CreatedDate, 23), N'|', CONVERT(NVARCHAR(10), ClosedDate, 23), N'|', IsActive));
    SELECT @read = COUNT(*) FROM stg.Department;
    MERGE dim.DimDepartment AS t
    USING stg.Department AS s ON t.DepartmentID = s.DepartmentID
    WHEN MATCHED AND t.HashDiff <> s.HashDiff THEN UPDATE SET
         DepartmentName = s.DepartmentName, DepartmentLevel = s.DepartmentLevel, ParentDepartmentName = s.ParentDepartmentName, DivisionName = s.DivisionName,
         OfficeName = s.OfficeName, CityName = s.CityName, RegionName = s.RegionName, CostCenterCode = s.CostCenterCode, CreatedDate = s.CreatedDate,
         ClosedDate = s.ClosedDate, IsActive = s.IsActive, HashDiff = s.HashDiff, LoadID = @LoadID, UpdatedAt = SYSDATETIME()
    WHEN NOT MATCHED BY TARGET THEN INSERT (DepartmentID, DepartmentName, DepartmentLevel, ParentDepartmentName, DivisionName, OfficeName, CityName, RegionName,
         CostCenterCode, CreatedDate, ClosedDate, IsActive, HashDiff, LoadID)
         VALUES (s.DepartmentID, s.DepartmentName, s.DepartmentLevel, s.ParentDepartmentName, s.DivisionName, s.OfficeName, s.CityName, s.RegionName,
         s.CostCenterCode, s.CreatedDate, s.ClosedDate, s.IsActive, s.HashDiff, @LoadID)
    OUTPUT $action INTO @act;
    SELECT @ins = ISNULL(SUM(IIF(act = N'INSERT', 1, 0)), 0), @upd = ISNULL(SUM(IIF(act = N'UPDATE', 1, 0)), 0) FROM @act; DELETE @act;
    SELECT @rej = COUNT(*) FROM etl.RejectedRecord WHERE LoadID = @LoadID AND SourceTable = N'org.Department';
    EXEC etl.usp_LogTableAudit @LoadID, N'dim.DimDepartment', @read, @ins, @upd, @rej;

    /* ---------------- DimPosition ---------------- */
    UPDATE stg.Position SET HashDiff = HASHBYTES('SHA2_256', CONCAT(PositionTitle, N'|', GradeNo, N'|', GradeName, N'|', GradeMinSalary, N'|', GradeMaxSalary, N'|',
            PositionCategory, N'|', SeniorityLevel, N'|', IsManagerial));
    SELECT @read = COUNT(*) FROM stg.Position;
    MERGE dim.DimPosition AS t
    USING stg.Position AS s ON t.PositionID = s.PositionID
    WHEN MATCHED AND t.HashDiff <> s.HashDiff THEN UPDATE SET
         PositionTitle = s.PositionTitle, GradeNo = s.GradeNo, GradeName = s.GradeName, GradeMinSalary = s.GradeMinSalary, GradeMaxSalary = s.GradeMaxSalary,
         PositionCategory = s.PositionCategory, SeniorityLevel = s.SeniorityLevel, IsManagerial = s.IsManagerial, HashDiff = s.HashDiff, LoadID = @LoadID, UpdatedAt = SYSDATETIME()
    WHEN NOT MATCHED BY TARGET THEN INSERT (PositionID, PositionTitle, GradeNo, GradeName, GradeMinSalary, GradeMaxSalary, PositionCategory, SeniorityLevel, IsManagerial, HashDiff, LoadID)
         VALUES (s.PositionID, s.PositionTitle, s.GradeNo, s.GradeName, s.GradeMinSalary, s.GradeMaxSalary, s.PositionCategory, s.SeniorityLevel, s.IsManagerial, s.HashDiff, @LoadID)
    OUTPUT $action INTO @act;
    SELECT @ins = ISNULL(SUM(IIF(act = N'INSERT', 1, 0)), 0), @upd = ISNULL(SUM(IIF(act = N'UPDATE', 1, 0)), 0) FROM @act; DELETE @act;
    SELECT @rej = COUNT(*) FROM etl.RejectedRecord WHERE LoadID = @LoadID AND SourceTable = N'org.Position';
    EXEC etl.usp_LogTableAudit @LoadID, N'dim.DimPosition', @read, @ins, @upd, @rej;

    /* ---------------- DimVacationType ---------------- */
    UPDATE stg.VacationType SET HashDiff = HASHBYTES('SHA2_256', CONCAT(TypeName, N'|', VacationGroup, N'|', IsPaid, N'|', CountsToAnnualLimit, N'|', DefaultDays));
    SELECT @read = COUNT(*) FROM stg.VacationType;
    MERGE dim.DimVacationType AS t
    USING stg.VacationType AS s ON t.VacationTypeID = s.VacationTypeID
    WHEN MATCHED AND t.HashDiff <> s.HashDiff THEN UPDATE SET
         TypeName = s.TypeName, VacationGroup = s.VacationGroup, IsPaid = s.IsPaid, CountsToAnnualLimit = s.CountsToAnnualLimit, DefaultDays = s.DefaultDays,
         HashDiff = s.HashDiff, LoadID = @LoadID, UpdatedAt = SYSDATETIME()
    WHEN NOT MATCHED BY TARGET THEN INSERT (VacationTypeID, TypeName, VacationGroup, IsPaid, CountsToAnnualLimit, DefaultDays, HashDiff, LoadID)
         VALUES (s.VacationTypeID, s.TypeName, s.VacationGroup, s.IsPaid, s.CountsToAnnualLimit, s.DefaultDays, s.HashDiff, @LoadID)
    OUTPUT $action INTO @act;
    SELECT @ins = ISNULL(SUM(IIF(act = N'INSERT', 1, 0)), 0), @upd = ISNULL(SUM(IIF(act = N'UPDATE', 1, 0)), 0) FROM @act; DELETE @act;
    SELECT @rej = COUNT(*) FROM etl.RejectedRecord WHERE LoadID = @LoadID AND SourceTable = N'ref.VacationType';
    EXEC etl.usp_LogTableAudit @LoadID, N'dim.DimVacationType', @read, @ins, @upd, @rej;

    /* ---------------- DimTerminationReason ---------------- */
    UPDATE stg.TerminationReason SET HashDiff = HASHBYTES('SHA2_256', CONCAT(ReasonName, N'|', LawReference, N'|', IsVoluntary, N'|', ReasonGroup));
    SELECT @read = COUNT(*) FROM stg.TerminationReason;
    MERGE dim.DimTerminationReason AS t
    USING stg.TerminationReason AS s ON t.TerminationReasonID = s.TerminationReasonID
    WHEN MATCHED AND t.HashDiff <> s.HashDiff THEN UPDATE SET
         ReasonName = s.ReasonName, LawReference = s.LawReference, IsVoluntary = s.IsVoluntary, ReasonGroup = s.ReasonGroup,
         HashDiff = s.HashDiff, LoadID = @LoadID, UpdatedAt = SYSDATETIME()
    WHEN NOT MATCHED BY TARGET THEN INSERT (TerminationReasonID, ReasonName, LawReference, IsVoluntary, ReasonGroup, HashDiff, LoadID)
         VALUES (s.TerminationReasonID, s.ReasonName, s.LawReference, s.IsVoluntary, s.ReasonGroup, s.HashDiff, @LoadID)
    OUTPUT $action INTO @act;
    SELECT @ins = ISNULL(SUM(IIF(act = N'INSERT', 1, 0)), 0), @upd = ISNULL(SUM(IIF(act = N'UPDATE', 1, 0)), 0) FROM @act; DELETE @act;
    SELECT @rej = COUNT(*) FROM etl.RejectedRecord WHERE LoadID = @LoadID AND SourceTable = N'ref.TerminationReason';
    EXEC etl.usp_LogTableAudit @LoadID, N'dim.DimTerminationReason', @read, @ins, @upd, @rej;

    COMMIT;
END;
GO

SELECT OBJECT_SCHEMA_NAME(object_id) + N'.' + name AS ObjectName, modify_date FROM sys.procedures WHERE name IN (N'usp_MergeDimensions', N'usp_StartRun');
GO
