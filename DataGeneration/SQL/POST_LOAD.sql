/* =====================================================================
   CourseWork4 | Stage 2 - POST_LOAD.sql
   Purpose : rebuilds disabled indexes, refreshes statistics, checks that constraints are trusted
             and runs the business-rule validation procedure (all rows must say OK).
   Run it by hand if the Python loader was interrupted after PRE_LOAD.
   ===================================================================== */
USE HR_OLTP;
GO
SET NOCOUNT ON;
DECLARE @sql NVARCHAR(MAX) = N'';
SELECT @sql += N'ALTER INDEX ALL ON ' + QUOTENAME(s.name) + N'.' + QUOTENAME(t.name) + N' REBUILD;' + CHAR(10)
FROM sys.tables t JOIN sys.schemas s ON s.schema_id = t.schema_id
WHERE t.temporal_type <> 1
  AND EXISTS (SELECT 1 FROM sys.indexes i WHERE i.object_id = t.object_id AND i.is_disabled = 1);
EXEC sys.sp_executesql @sql;
GO
EXEC sys.sp_updatestats;
GO
SELECT (SELECT COUNT(*) FROM sys.indexes WHERE is_disabled = 1)                         AS StillDisabledIndexes,
       (SELECT COUNT(*) FROM sys.foreign_keys WHERE is_not_trusted = 1)                  AS UntrustedForeignKeys,
       (SELECT COUNT(*) FROM sys.check_constraints WHERE is_not_trusted = 1)             AS UntrustedChecks;
GO
EXEC hr.usp_CheckBusinessRules;
GO
