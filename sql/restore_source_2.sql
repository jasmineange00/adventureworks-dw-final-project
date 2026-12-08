SET NOCOUNT ON;
USE master;
GO

DECLARE @bak NVARCHAR(400) = N'/var/opt/mssql/backup/AW_Source_2.bak';

-- 1. Read the list of files inside the backup (column layout of SQL Server 2016-2022)
DECLARE @files TABLE (
    LogicalName          NVARCHAR(128),
    PhysicalName         NVARCHAR(260),
    [Type]               CHAR(1),
    FileGroupName        NVARCHAR(128),
    Size                 NUMERIC(20,0),
    MaxSize              NUMERIC(20,0),
    FileID               BIGINT,
    CreateLSN            NUMERIC(25,0),
    DropLSN              NUMERIC(25,0),
    UniqueID             UNIQUEIDENTIFIER,
    ReadOnlyLSN          NUMERIC(25,0),
    ReadWriteLSN         NUMERIC(25,0),
    BackupSizeInBytes    BIGINT,
    SourceBlockSize      INT,
    FileGroupID          INT,
    LogGroupGUID         UNIQUEIDENTIFIER,
    DifferentialBaseLSN  NUMERIC(25,0),
    DifferentialBaseGUID UNIQUEIDENTIFIER,
    IsReadOnly           BIT,
    IsPresent            BIT,
    TDEThumbprint        VARBINARY(32),
    SnapshotURL          NVARCHAR(360)
);
INSERT INTO @files EXEC (N'RESTORE FILELISTONLY FROM DISK = N''' + @bak + N'''');

-- 2. Build one MOVE clause per file (data -> .mdf, log -> .ldf)
DECLARE @move NVARCHAR(MAX) = N'';
SELECT @move = @move
     + N', MOVE N''' + REPLACE(LogicalName, N'''', N'''''') + N''' TO N''/var/opt/mssql/data/AdventureWorks_'
     + CAST(FileID AS NVARCHAR(10))
     + CASE [Type] WHEN 'L' THEN N'.ldf' WHEN 'D' THEN N'.mdf' ELSE N'' END
     + N''''
FROM @files
ORDER BY FileID;

PRINT 'Files found in backup:';
SELECT LogicalName, [Type] FROM @files ORDER BY FileID;

-- 3. Kick out other connections, restore over the existing database, re-open it
IF DB_ID(N'AdventureWorks') IS NOT NULL
    ALTER DATABASE AdventureWorks SET SINGLE_USER WITH ROLLBACK IMMEDIATE;

DECLARE @sql NVARCHAR(MAX) =
      N'RESTORE DATABASE AdventureWorks FROM DISK = N''' + @bak + N''''
    + N' WITH REPLACE, STATS = 10' + @move + N';';
PRINT @sql;
EXEC (@sql);

ALTER DATABASE AdventureWorks SET MULTI_USER;
PRINT 'AdventureWorks restored from AW_Source_2.bak';
GO