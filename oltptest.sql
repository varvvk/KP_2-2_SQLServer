
SET STATISTICS TIME ON;

SELECT * FROM medc.UsersMemoryOptimized;

SET STATISTICS TIME OFF;

---------------------------------------------------------------
CREATE TABLE medc.UsersNONOptimized (
    UserID INT PRIMARY KEY NONCLUSTERED,
    Password NVARCHAR(100) NOT NULL,      
    PasswordHash NVARCHAR(500) NOT NULL,    
    RoleID INT NOT NULL,
    RegistrationDate DATETIME NOT NULL DEFAULT GETDATE()
);

DECLARE @i INT = 1;
WHILE @i <= 100000
BEGIN
    DECLARE @randomDays INT = CAST(RAND(CHECKSUM(NEWID())) * 365 AS INT);
    DECLARE @password NVARCHAR(100) = 'password' + CAST(@i AS NVARCHAR(10));
    
    INSERT INTO medc.UsersNONOptimized (UserID, Password, PasswordHash, RoleID, RegistrationDate)
    VALUES (
        @i,
        @password,
        CONVERT(NVARCHAR(500), HASHBYTES('SHA2_256', @password), 2), -- נואכüםûי ץ‎ר ןאנמכÿ
        CASE 
            WHEN @i <= 5 THEN 4
            WHEN @i <= 105 THEN 3
            ELSE 2
        END,
        DATEADD(DAY, -@randomDays, GETDATE())
    );
    
    SET @i = @i + 1;
END;

-----------------------------------------------------------------------------

SET STATISTICS TIME ON;

SELECT * FROM medc.UsersNONOptimized;

SET STATISTICS TIME OFF;