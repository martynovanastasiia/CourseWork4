/* =====================================================================
   CourseWork4 | Variant 7 "HR Management" | Stage 1 - Physical design
   File    : CREATE_DATABASE.sql
   Purpose : Creates OLTP database HR_OLTP with 4 filegroups
             (PRIMARY, FG_DATA, FG_INDEX, FG_ARCHIVE) and sane options.
   Run in  : SSMS, connected to Database Engine (LAPTOP-K6GUM27V\LOCALHOST)
   Notes   : Files are created in the instance default data/log folders.
             Script is safe to re-run: it skips creation if DB exists.
   ===================================================================== */
USE master;
GO

DECLARE @data NVARCHAR(260) = CONVERT(NVARCHAR(260), SERVERPROPERTY('InstanceDefaultDataPath'));
DECLARE @log  NVARCHAR(260) = CONVERT(NVARCHAR(260), SERVERPROPERTY('InstanceDefaultLogPath'));

IF DB_ID(N'HR_OLTP') IS NOT NULL
    PRINT N'Database HR_OLTP already exists - creation skipped.';
ELSE
BEGIN
    DECLARE @sql NVARCHAR(MAX) = N'
CREATE DATABASE HR_OLTP
ON PRIMARY
    (NAME = N''HR_OLTP_primary'', FILENAME = N''' + @data + N'HR_OLTP_primary.mdf'', SIZE = 64MB,  FILEGROWTH = 64MB),
FILEGROUP FG_DATA
    (NAME = N''HR_OLTP_data1'',   FILENAME = N''' + @data + N'HR_OLTP_data1.ndf'',   SIZE = 1GB,   FILEGROWTH = 256MB),
FILEGROUP FG_INDEX
    (NAME = N''HR_OLTP_index1'',  FILENAME = N''' + @data + N'HR_OLTP_index1.ndf'',  SIZE = 512MB, FILEGROWTH = 256MB),
FILEGROUP FG_ARCHIVE
    (NAME = N''HR_OLTP_archive1'',FILENAME = N''' + @data + N'HR_OLTP_archive1.ndf'',SIZE = 256MB, FILEGROWTH = 128MB)
LOG ON
    (NAME = N''HR_OLTP_log'',     FILENAME = N''' + @log  + N'HR_OLTP_log.ldf'',     SIZE = 256MB, FILEGROWTH = 128MB)
COLLATE Ukrainian_CI_AS;';
    EXEC (@sql);
    PRINT N'Database HR_OLTP created.';
END
GO

/* ---- Database options ---- */
ALTER DATABASE HR_OLTP MODIFY FILEGROUP FG_DATA DEFAULT;          -- user tables go to FG_DATA
ALTER DATABASE HR_OLTP SET COMPATIBILITY_LEVEL = 160;             -- SQL Server 2022
ALTER DATABASE HR_OLTP SET RECOVERY SIMPLE;                       -- bulk loads of millions of rows
ALTER DATABASE HR_OLTP SET READ_COMMITTED_SNAPSHOT ON WITH ROLLBACK IMMEDIATE; -- readers do not block writers
ALTER DATABASE HR_OLTP SET AUTO_UPDATE_STATISTICS_ASYNC ON;
ALTER DATABASE HR_OLTP SET QUERY_STORE = ON;                      -- for the performance analysis chapter
GO

/* ---- Verification (take a screenshot of these result sets) ---- */
USE HR_OLTP;
GO
SELECT DB_NAME() AS DatabaseName,
       DATABASEPROPERTYEX(DB_NAME(), 'Collation') AS Collation,
       DATABASEPROPERTYEX(DB_NAME(), 'Recovery')  AS RecoveryModel;

SELECT fg.name AS FileGroup, fg.is_default AS IsDefault,
       f.name AS LogicalFile, f.physical_name AS PhysicalPath, f.size * 8 / 1024 AS SizeMB
FROM sys.filegroups fg
JOIN sys.database_files f ON f.data_space_id = fg.data_space_id
ORDER BY fg.data_space_id;
GO
