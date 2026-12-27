/* =====================================================================
   CourseWork4 | Stage 2 - PRE_LOAD.sql
   Purpose : disables all non-clustered indexes (incl. columnstore) so that millions of rows load fast.
             POST_LOAD.sql rebuilds them (a rebuild also re-validates the unique filtered indexes).
   ===================================================================== */
USE HR_OLTP;
GO
SET NOCOUNT ON;
DECLARE @sql NVARCHAR(MAX) = N'';
SELECT @sql += N'ALTER INDEX ' + QUOTENAME(i.name) + N' ON ' + QUOTENAME(s.name) + N'.' + QUOTENAME(t.name) + N' DISABLE;' + CHAR(10)
FROM sys.indexes i
JOIN sys.tables t  ON t.object_id = i.object_id
JOIN sys.schemas s ON s.schema_id = t.schema_id
WHERE i.type IN (2, 6) AND i.is_primary_key = 0 AND i.is_unique_constraint = 0 AND i.is_disabled = 0
  AND t.temporal_type <> 1;                       -- skip the history table
EXEC sys.sp_executesql @sql;
SELECT COUNT(*) AS DisabledIndexes FROM sys.indexes WHERE is_disabled = 1;
GO
