ALTER DATABASE MedicalCenter
ADD FILEGROUP InMemMedicalCenterFG CONTAINS MEMORY_OPTIMIZED_DATA ;

ALTER DATABASE MedicalCenter
ADD FILE (
    NAME=InMemMedicalCenterFile, 
    FILENAME='C:\Program Files\Microsoft SQL Server\MSSQL16.MSSQLSERVER\MSSQL\DATA\InMemMedicalCenterFile.ndf') 
TO FILEGROUP InMemMedicalCenterFG;

SELECT 
    sfg.name Name, 
    sdf.name logicalFileName,
    sfg.type_desc, 
    sdf.physical_name
FROM sys.filegroups sfg JOIN sys.database_files sdf ON sfg.data_space_id = sdf.data_space_id 
WHERE sfg.type = 'FX' AND sdf.type = 2

CREATE TABLE medc.UsersMemoryOptimized (
    UserID INT PRIMARY KEY NONCLUSTERED,
    PasswordHash NVARCHAR(500) NOT NULL,
    RoleID INT NOT NULL,
    RegistrationDate DATETIME NOT NULL DEFAULT GETDATE()
) WITH (MEMORY_OPTIMIZED = ON, DURABILITY = SCHEMA_AND_DATA);
