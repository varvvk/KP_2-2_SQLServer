--импорт данных из XML
CREATE OR ALTER PROCEDURE LoadPatientDataFromXML
    @XMLData XML   -- Параметр для XML-данных
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @AdminUserID INT;
    DECLARE @RoleID INT;
    -- Получаем ID текущего пользователя из сессии
    SELECT @AdminUserID = CAST(SESSION_CONTEXT(N'UserID') AS INT);

    IF @AdminUserID IS NULL
    BEGIN
        SELECT 'User not authorized in session.' AS Result;
        RETURN;
    END
    -- Проверяем, что это администратор
    SELECT @RoleID = RoleID
    FROM medc.UsersMemoryOptimized
    WHERE UserID = @AdminUserID;

    IF @RoleID <> 4
    BEGIN
        SELECT 'Access denied: only administrators can upload data.' AS Result;
        RETURN;
    END
    -- Создаём временную таблицу для загрузки данных
    CREATE TABLE #TempPatients (
        PatientID INT,
        UserID INT,
        FullName NVARCHAR(200),
        BirthDate DATE,
        Address NVARCHAR(MAX),
        Gender NVARCHAR(10)
    );
    -- Преобразуем XML в строки и вставляем в таблицу
    INSERT INTO #TempPatients (PatientID, UserID, FullName, BirthDate, Address, Gender)
    SELECT 
        Patient.value('(PatientID)[1]', 'INT'),
        Patient.value('(UserID)[1]', 'INT'),
        Patient.value('(FullName)[1]', 'NVARCHAR(200)'),
        Patient.value('(BirthDate)[1]', 'DATE'),
        Patient.value('(Address)[1]', 'NVARCHAR(MAX)'),
        Patient.value('(Gender)[1]', 'NVARCHAR(10)')
    FROM @XMLData.nodes('/Patients/medc.Patients') AS XTbl(Patient);
    -- Проверяем результат
    SELECT * FROM #TempPatients;
    -- Уведомление о успешной загрузке данных
    SELECT 'Patients data successfully uploaded.' AS Result;
END;
GO
--------------------------------------------------------------

DECLARE @xml XML;

SET @xml = 
    (SELECT *
     FROM medc.Patients
     FOR XML AUTO, ELEMENTS, ROOT('Patients'));

-- Вызов процедуры для загрузки данных
EXEC LoadPatientDataFromXML @XMLData = @xml;