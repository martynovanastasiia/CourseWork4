/* =====================================================================
   CourseWork4 | Variant 7 "HR Management" | Stage 3 - Data Warehouse
   File    : DW/CREATE_DW_PROCEDURES.sql
   Purpose : ETL framework used by SSIS packages (Execute SQL Tasks / event handlers)
     etl.usp_StartRun        opens a run (package execution) and returns LoadID
     etl.usp_EndRun          closes the run with status and row counts (totals include child packages)
     etl.usp_LogTableAudit   rows read / inserted / updated / rejected per target table
     etl.usp_LogError        technical error written by the OnError event handler
     etl.usp_GetWatermark    last loaded id / period of a table (incremental loading)
     etl.usp_SetWatermark    moves the watermark forward after a successful load
     etl.usp_TruncateStaging empties all staging tables
     etl.usp_ResetWarehouse  (development) empties facts and dimensions, keeps unknown members
     etl.vw_RunSummary       readable audit view for screenshots
   ===================================================================== */
USE HR_DW;
GO

CREATE OR ALTER PROCEDURE etl.usp_StartRun
    @PackageName NVARCHAR(200), @ParentLoadID INT = NULL, @LoadID INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT etl.LoadRun (ParentLoadID, PackageName, StartTime, Status, ExecutedBy, MachineName)
    VALUES (@ParentLoadID, @PackageName, SYSDATETIME(), 'Running', SUSER_SNAME(), HOST_NAME());
    SET @LoadID = CAST(SCOPE_IDENTITY() AS INT);
END;
GO

CREATE OR ALTER PROCEDURE etl.usp_EndRun
    @LoadID INT, @Status VARCHAR(12), @ErrorMessage NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    -- totals = own audit rows + audit rows of child packages
    UPDATE r SET EndTime = SYSDATETIME(), Status = @Status, ErrorMessage = @ErrorMessage,
           RowsRead     = a.RowsRead,     RowsInserted = a.RowsInserted,
           RowsUpdated  = a.RowsUpdated,  RowsRejected = a.RowsRejected
    FROM etl.LoadRun r
    CROSS APPLY (SELECT SUM(RowsRead) AS RowsRead, SUM(RowsInserted) AS RowsInserted, SUM(RowsUpdated) AS RowsUpdated, SUM(RowsRejected) AS RowsRejected
                 FROM etl.TableAudit t
                 WHERE t.LoadID = r.LoadID OR t.LoadID IN (SELECT LoadID FROM etl.LoadRun WHERE ParentLoadID = r.LoadID)) a
    WHERE r.LoadID = @LoadID;
END;
GO

CREATE OR ALTER PROCEDURE etl.usp_LogTableAudit
    @LoadID INT, @TargetTable NVARCHAR(128), @RowsRead BIGINT = 0, @RowsInserted BIGINT = 0, @RowsUpdated BIGINT = 0, @RowsRejected BIGINT = 0
AS
BEGIN
    SET NOCOUNT ON;
    INSERT etl.TableAudit (LoadID, TargetTable, RowsRead, RowsInserted, RowsUpdated, RowsRejected)
    VALUES (@LoadID, @TargetTable, ISNULL(@RowsRead, 0), ISNULL(@RowsInserted, 0), ISNULL(@RowsUpdated, 0), ISNULL(@RowsRejected, 0));
END;
GO

CREATE OR ALTER PROCEDURE etl.usp_LogError
    @LoadID INT = NULL, @PackageName NVARCHAR(200) = NULL, @TaskName NVARCHAR(200) = NULL, @ErrorCode INT = NULL, @ErrorDescription NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT etl.ErrorLog (LoadID, PackageName, TaskName, ErrorCode, ErrorDescription)
    VALUES (@LoadID, @PackageName, @TaskName, @ErrorCode, @ErrorDescription);
END;
GO

CREATE OR ALTER PROCEDURE etl.usp_GetWatermark
    @TableName NVARCHAR(128), @LastLoadedID BIGINT OUTPUT, @LastLoadedPeriod INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM etl.Watermark WHERE TableName = @TableName)
        INSERT etl.Watermark (TableName) VALUES (@TableName);
    SELECT @LastLoadedID = LastLoadedID, @LastLoadedPeriod = LastLoadedPeriod FROM etl.Watermark WHERE TableName = @TableName;
END;
GO

CREATE OR ALTER PROCEDURE etl.usp_SetWatermark
    @TableName NVARCHAR(128), @LastLoadedID BIGINT, @LastLoadedPeriod INT = 0, @LoadID INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE etl.Watermark
    SET LastLoadedID = IIF(@LastLoadedID > LastLoadedID, @LastLoadedID, LastLoadedID),
        LastLoadedPeriod = IIF(@LastLoadedPeriod > LastLoadedPeriod, @LastLoadedPeriod, LastLoadedPeriod),
        LastLoadID = @LoadID, UpdatedAt = SYSDATETIME()
    WHERE TableName = @TableName;
END;
GO

CREATE OR ALTER PROCEDURE etl.usp_TruncateStaging
AS
BEGIN
    SET NOCOUNT ON;
    TRUNCATE TABLE stg.Department;
    TRUNCATE TABLE stg.Position;
    TRUNCATE TABLE stg.VacationType;
    TRUNCATE TABLE stg.TerminationReason;
    TRUNCATE TABLE stg.Employee;
END;
GO

CREATE OR ALTER PROCEDURE etl.usp_ResetWarehouse
AS
BEGIN
    SET NOCOUNT ON;
    TRUNCATE TABLE fact.FactVacation;
    TRUNCATE TABLE fact.FactEmployeeEvent;
    TRUNCATE TABLE fact.FactWorkforceMonthly;
    TRUNCATE TABLE fact.FactCompensationYearly;
    DELETE FROM dim.DimEmployee        WHERE EmployeeKey > 0;
    DELETE FROM dim.DimDepartment      WHERE DepartmentKey > 0;
    DELETE FROM dim.DimPosition        WHERE PositionKey > 0;
    DELETE FROM dim.DimVacationType    WHERE VacationTypeKey > 0;
    DELETE FROM dim.DimTerminationReason WHERE TerminationReasonKey > 0;
    EXEC etl.usp_TruncateStaging;
    UPDATE etl.Watermark SET LastLoadedID = 0, LastLoadedPeriod = 0, LastLoadID = NULL, UpdatedAt = SYSDATETIME();
    -- logs (etl.LoadRun, TableAudit, ErrorLog, RejectedRecord) are kept on purpose
    SELECT N'Warehouse reset done' AS Status;
END;
GO

CREATE OR ALTER VIEW etl.vw_RunSummary
AS
SELECT r.LoadID, r.ParentLoadID, r.PackageName, r.Status, r.StartTime, r.EndTime,
       DATEDIFF(SECOND, r.StartTime, ISNULL(r.EndTime, SYSDATETIME())) AS DurationSec,
       r.RowsRead, r.RowsInserted, r.RowsUpdated, r.RowsRejected, r.ErrorMessage
FROM etl.LoadRun r;
GO

/* ---------- self-test (screenshot): opens and closes a run, then removes it ---------- */
DECLARE @id INT;
EXEC etl.usp_StartRun @PackageName = N'SelfTest.dtsx', @LoadID = @id OUTPUT;
EXEC etl.usp_LogTableAudit @LoadID = @id, @TargetTable = N'dim.Test', @RowsRead = 10, @RowsInserted = 8, @RowsUpdated = 1, @RowsRejected = 1;
EXEC etl.usp_EndRun @LoadID = @id, @Status = 'Succeeded';
SELECT * FROM etl.vw_RunSummary WHERE LoadID = @id;
DELETE FROM etl.TableAudit WHERE LoadID = @id;
DELETE FROM etl.LoadRun WHERE LoadID = @id;
DBCC CHECKIDENT (N'etl.LoadRun', RESEED, 0) WITH NO_INFOMSGS;
SELECT OBJECT_SCHEMA_NAME(object_id) + N'.' + name AS ObjectName, type_desc FROM sys.objects WHERE schema_id = SCHEMA_ID(N'etl') AND type IN ('P', 'V') ORDER BY type_desc, name;
GO
