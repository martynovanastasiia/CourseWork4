/* =====================================================================
   CourseWork4 | Stage 2 - BACKUP_DATABASE.sql
   Purpose : compressed full backup of HR_OLTP into the instance default backup folder + verification.
   NEVER commit the .bak file to GitHub (it is in .gitignore): upload it to cloud storage and put the link in README.
   ===================================================================== */
USE master;
GO
DECLARE @dir NVARCHAR(4000), @file NVARCHAR(260);
EXEC master.dbo.xp_instance_regread N'HKEY_LOCAL_MACHINE', N'Software\Microsoft\MSSQLServer\MSSQLServer', N'BackupDirectory', @dir OUTPUT;
SET @file = @dir + N'\HR_OLTP_after_data_load.bak';
PRINT N'Backup file: ' + @file;
BACKUP DATABASE HR_OLTP TO DISK = @file WITH INIT, COMPRESSION, CHECKSUM, STATS = 10,
       NAME = N'HR_OLTP full backup after data generation';
RESTORE VERIFYONLY FROM DISK = @file WITH CHECKSUM;
SELECT TOP (1) database_name, backup_finish_date, CAST(backup_size / 1048576.0 AS DECIMAL(10,1)) AS SizeMB,
       CAST(compressed_backup_size / 1048576.0 AS DECIMAL(10,1)) AS CompressedMB
FROM msdb.dbo.backupset WHERE database_name = N'HR_OLTP' ORDER BY backup_finish_date DESC;
GO
