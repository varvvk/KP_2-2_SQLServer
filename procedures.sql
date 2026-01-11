SELECT CAST(SESSION_CONTEXT(N'UserID') AS INT) AS SessionUserID;
--просмотр информации о медицинском центре, сортировка и фильтрация
CREATE OR ALTER PROCEDURE GetServices
    @Category NVARCHAR(100) = NULL,
    @SortByPrice BIT = 1 -- 1 = по возрастанию, 0 = по убыванию
AS
BEGIN
    SET NOCOUNT ON;

    SELECT  ServiceID, ServiceName, Category, Description, Price
    FROM medc.Services
    WHERE (@Category IS NULL OR Category = @Category)
    ORDER BY 
        CASE WHEN @SortByPrice = 1 THEN Price END ASC,
        CASE WHEN @SortByPrice = 0 THEN Price END DESC;
END;
------------------------------------------------------------------------
--ПРЕДСТАВЛЕНИЕ!!!
--авторизация в системе
CREATE VIEW UserFullNamesView AS
SELECT UserID, FullName FROM medc.Patients
UNION
SELECT UserID, FullName FROM medc.Doctors
UNION
SELECT UserID, FullName FROM medc.Administrators;

select * from UserFullNamesView WHERE FullName = 'Пациент Тест3';

CREATE OR ALTER PROCEDURE AuthenticateUser
    @FullName NVARCHAR(200),
    @Password NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @UserID INT;
    DECLARE @PasswordHash NVARCHAR(500);
    -- Поиск UserID по имени
    SELECT @UserID = UserID
    FROM UserFullNamesView
    WHERE FullName = @FullName;

    IF @UserID IS NULL
    BEGIN
        EXEC sys.sp_set_session_context @key = N'UserID', @value = NULL;
        SELECT 'User not found' AS Result;
        RETURN;
    END
    -- Хэширование пароля
    SET @PasswordHash = CONVERT(NVARCHAR(500), HASHBYTES('SHA2_256', @Password), 2);

    IF EXISTS (
        SELECT 1
        FROM medc.UsersMemoryOptimized
        WHERE UserID = @UserID AND PasswordHash = @PasswordHash
    )
    BEGIN
        -- Сохраняем UserID в сессии
        EXEC sys.sp_set_session_context @key = N'UserID', @value = @UserID;
        SELECT 'Authentication successful' AS Result;
    END
    ELSE
    BEGIN
        -- Сброс UserID в сессии
        EXEC sys.sp_set_session_context @key = N'UserID', @value = NULL;
        SELECT 'Authentication failed' AS Result;
    END
END;
GO
-------------------------------------------------------------------
--ФУНКЦИЯ!!
--просмотр расписания приёмов врачей
CREATE OR ALTER FUNCTION dbo.GetDoctorSchedule()
RETURNS TABLE
AS
RETURN
(
    SELECT 
        FORMAT(ds.DateTime, 'yyyy-MM-dd HH:mm') AS Приём,
        d.FullName AS Врач,
        d.Category AS Категория
    FROM medc.DoctorSchedules ds
    JOIN medc.Doctors d ON ds.DoctorID = d.DoctorID
    WHERE 
        ds.Status = 'Свободен' AND
        ds.DateTime >= GETDATE()
);
----------------------------------------------------------------------------
--просмотр информации о врачах
CREATE or alter PROCEDURE dbo.GetDoctorsWithServices
AS
BEGIN
    SELECT 
        d.FullName AS Врач,
        d.Category AS Категория_Врача,
        d.Qualification AS Квалификация_Врача,
        ISNULL(STRING_AGG(CONCAT(s.ServiceName, ' (', FORMAT(s.Price, 'N2'), ')'), ', '), 'Нет доступных услуг') AS Услуги
    FROM medc.Doctors d
    LEFT JOIN medc.Services s 
        ON LEFT(d.Category, 5) = LEFT(s.Category, 5)
    GROUP BY 
        d.FullName,
        d.Category,
        d.Qualification
    ORDER BY d.Category, d.FullName;
END;
--------------------------------------------------------------------------
--регистрация аккаунта
CREATE or ALTER PROCEDURE RegisterPatient
    @Password NVARCHAR(100),
    @FullName NVARCHAR(200),
    @BirthDate DATE,
    @Address NVARCHAR(MAX),
    @Gender NVARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @ExistingUserID INT;
    DECLARE @PasswordHash NVARCHAR(500);

    -- Проверка на существующего пациента с теми же данными
    SELECT @ExistingUserID = p.UserID
    FROM medc.Patients p
    JOIN medc.UsersMemoryOptimized u ON u.UserID = p.UserID
    WHERE p.FullName = @FullName
      AND p.BirthDate = @BirthDate
      AND p.Address = @Address
      AND p.Gender = @Gender;

    IF @ExistingUserID IS NOT NULL
    BEGIN
        SELECT 'User already exists' AS Result;
        RETURN;
    END
	-- Проверка, что дата корректна и не в будущем
	IF TRY_CONVERT(DATE, @BirthDate) IS NULL OR TRY_CONVERT(DATE, @BirthDate) > GETDATE()
	BEGIN
		SELECT 'Invalid birth date' AS Result;
		RETURN;
	END
	-- Хэширование пароля
    SET @PasswordHash = CONVERT(NVARCHAR(500), HASHBYTES('SHA2_256', @Password), 2);

    -- Вставка в UsersMemoryOptimized
    DECLARE @NewUserID INT = (
        SELECT ISNULL(MAX(UserID), 0) + 1 FROM medc.UsersMemoryOptimized
    );

    INSERT INTO medc.UsersMemoryOptimized (UserID, Password, PasswordHash, RoleID, RegistrationDate)
    VALUES (@NewUserID, @Password, @PasswordHash, 2, GETDATE());  -- RoleID = 2 для пациента

    -- Вставка в Patients
    INSERT INTO medc.Patients (UserID, FullName, BirthDate, Address, Gender)
    VALUES (@NewUserID, @FullName, @BirthDate, @Address, @Gender);

    SELECT 'Registration successful' AS Result;
END;
-----------------------------------------------------------------------------
--запись на прием
CREATE OR ALTER PROCEDURE RegisterForAppointment
    @DoctorFullName NVARCHAR(200),
    @AppointmentTime VARCHAR(16),
    @ServiceID INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @UserID INT;
    DECLARE @RoleID INT;
    DECLARE @PatientID INT;
    DECLARE @DoctorID INT;
    DECLARE @DoctorCategory NVARCHAR(100);
    DECLARE @ScheduleID INT;
    DECLARE @AppointmentDate DATETIME;
    DECLARE @InsertedAppointmentID INT;
    DECLARE @ServiceCategory NVARCHAR(100);
    -- Получаем UserID из сессии
    SELECT @UserID = CAST(SESSION_CONTEXT(N'UserID') AS INT);

    IF @UserID IS NULL
    BEGIN
        SELECT 'User not authorized in session.' AS Result;
        RETURN;
    END
    -- Получаем RoleID для текущего пользователя
    SELECT @RoleID = RoleID
    FROM medc.UsersMemoryOptimized
    WHERE UserID = @UserID;

    IF @RoleID <> 2
    BEGIN
        SELECT 'Access denied: only Patients can register for appointments.' AS Result;
        RETURN;
    END
    -- Проверяем, что у пользователя есть пациентский профиль
    SELECT @PatientID = PatientID
    FROM medc.Patients
    WHERE UserID = @UserID;

    IF @PatientID IS NULL
    BEGIN
        SELECT 'Patient profile not found.' AS Result;
        RETURN;
    END
    -- Получаем ID и категорию врача по полному имени
    SELECT @DoctorID = DoctorID, @DoctorCategory = Category
    FROM medc.Doctors
    WHERE FullName = @DoctorFullName;

    IF @DoctorID IS NULL
    BEGIN
        SELECT 'Doctor not found.' AS Result;
        RETURN;
    END
    -- Проверяем существование услуги и получаем ее категорию
    SELECT @ServiceCategory = Category
    FROM medc.Services
    WHERE ServiceID = @ServiceID;

    IF @ServiceCategory IS NULL
    BEGIN
        SELECT 'Service not found.' AS Result;
        RETURN;
    END
    -- Проверяем соответствие категории врача и услуги
    IF @DoctorCategory <> @ServiceCategory
    BEGIN
        SELECT 'Selected service does not match the doctor''s category.' AS Result;
        RETURN;
    END
    -- Ищем доступное расписание для приёма
    SELECT 
        @ScheduleID = ScheduleID,
        @AppointmentDate = DateTime
    FROM medc.DoctorSchedules
    WHERE DoctorID = @DoctorID
      AND CONVERT(VARCHAR(16), DateTime, 120) = @AppointmentTime
      AND Status = N'Свободен';

    IF @ScheduleID IS NULL
    BEGIN
        SELECT 'Selected appointment time is not available.' AS Result;
        RETURN;
    END
    -- Проверка на прошедшую дату
    IF @AppointmentDate < GETDATE()
    BEGIN
        SELECT 'Cannot register for a past appointment.' AS Result;
        RETURN;
    END
    -- Обновляем статус расписания
    UPDATE medc.DoctorSchedules
    SET Status = N'Занят'
    WHERE ScheduleID = @ScheduleID;
    -- Вставляем приём с указанием ServiceID
    INSERT INTO medc.Appointments (PatientID, DoctorID, AppointmentDate, ServiceID, Status)
    VALUES (@PatientID, @DoctorID, @AppointmentDate, @ServiceID, N'Ожидает');

    SET @InsertedAppointmentID = SCOPE_IDENTITY();

    SELECT 
        'Appointment successfully registered.' AS Result,
        @InsertedAppointmentID AS AppointmentID;
END;
GO
  -----------------------------------------------------------------------------------------------------
  --просмотр своих приемов
  CREATE OR ALTER PROCEDURE GetMyAppointments
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @UserID INT;
    DECLARE @PatientID INT;
	DECLARE @RoleID INT;
    -- Получаем UserID из сессии
    SELECT @UserID = CAST(SESSION_CONTEXT(N'UserID') AS INT);

    IF @UserID IS NULL
    BEGIN
        SELECT 'User not authorized in session.' AS Result;
        RETURN;
    END
	SELECT @RoleID = RoleID
    FROM medc.UsersMemoryOptimized
    WHERE UserID = @UserID;

    IF @RoleID <> 2
    BEGIN
        SELECT 'Access denied: only Patients can can view their appointments.' AS Result;
        RETURN;
    END
    -- Получаем PatientID по UserID
    SELECT @PatientID = PatientID
    FROM medc.Patients
    WHERE UserID = @UserID;

    IF @PatientID IS NULL
    BEGIN
        SELECT 'Patient profile not found.' AS Result;
        RETURN;
    END
    -- Выводим список приёмов с названием услуги
    SELECT 
        a.AppointmentID,
        d.FullName AS DoctorName,
        s.ServiceName,
        a.AppointmentDate,
        a.Status
    FROM medc.Appointments a
    JOIN medc.Doctors d ON a.DoctorID = d.DoctorID
    JOIN medc.Services s ON a.ServiceID = s.ServiceID
    WHERE a.PatientID = @PatientID
    ORDER BY a.AppointmentDate DESC;
END;
GO
--------------------------------------------------------
--отмена приема
CREATE OR ALTER PROCEDURE CancelAppointment
    @AppointmentID INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @UserID INT;
    DECLARE @PatientID INT;
    DECLARE @DoctorID INT;
    DECLARE @AppointmentDate DATETIME;
	DECLARE @RoleID INT;
    -- Получаем UserID из сессии
    SELECT @UserID = CAST(SESSION_CONTEXT(N'UserID') AS INT);

    IF @UserID IS NULL
    BEGIN
        SELECT 'User not authorized in session.' AS Result;
        RETURN;
    END
	SELECT @RoleID = RoleID
    FROM medc.UsersMemoryOptimized
    WHERE UserID = @UserID;

    IF @RoleID <> 2
    BEGIN
        SELECT 'Access denied: only Patients can cancel appointments.' AS Result;
        RETURN;
	END
    -- Получаем PatientID по UserID
    SELECT @PatientID = PatientID
    FROM medc.Patients
    WHERE UserID = @UserID;

    IF @PatientID IS NULL
    BEGIN
        SELECT 'Patient profile not found.' AS Result;
        RETURN;
    END
    -- Проверяем, что приём принадлежит пациенту
    SELECT 
        @DoctorID = DoctorID,
        @AppointmentDate = AppointmentDate
    FROM medc.Appointments
    WHERE AppointmentID = @AppointmentID AND PatientID = @PatientID;

    IF @DoctorID IS NULL
    BEGIN
        SELECT 'Appointment not found or does not belong to current user.' AS Result;
        RETURN;
    END
    -- Обновляем статус приёма
    UPDATE medc.Appointments
    SET Status = N'Отменен'
    WHERE AppointmentID = @AppointmentID;

    -- Обновляем расписание врача (делаем снова свободным)
    UPDATE medc.DoctorSchedules
    SET Status = N'Свободен'
    WHERE DoctorID = @DoctorID
      AND DateTime = @AppointmentDate;
    
    SELECT 'Appointment successfully canceled.' AS Result;
END;
GO
--------------------------------------------------------------
--просмотр своего расписания
CREATE OR ALTER PROCEDURE GetDoctorAppointments
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @UserID INT;
    DECLARE @RoleID INT;
    DECLARE @DoctorID INT;
    -- Получаем UserID из сессии
    SELECT @UserID = CAST(SESSION_CONTEXT(N'UserID') AS INT);

    IF @UserID IS NULL
    BEGIN
        SELECT 'User not authorized in session.' AS Result;
        RETURN;
    END
    SELECT @RoleID = RoleID
    FROM medc.UsersMemoryOptimized
    WHERE UserID = @UserID;
    IF @RoleID <> 3
    BEGIN
        SELECT 'Access denied: only Doctors can view their schedule.' AS Result;
        RETURN;
    END
    -- Получаем DoctorID для текущего пользователя
    SELECT @DoctorID = DoctorID
    FROM medc.Doctors
    WHERE UserID = @UserID;

    IF @DoctorID IS NULL
    BEGIN
        SELECT 'Doctor profile not found.' AS Result;
        RETURN;
    END
    -- Получаем расписание для данного врача из таблицы DoctorSchedules и связанное с приёмами из таблицы Appointments
    -- Фильтруем только на сегодняшний день и будущие даты
    SELECT 
        ds.DateTime AS ScheduleDate,
        ds.Status AS ScheduleStatus,
        a.AppointmentID,
        a.Status AS AppointmentStatus,
		s.ServiceName,
        p.FullName AS PatientName,
		a.PatientID AS PatientID
    FROM medc.DoctorSchedules ds
    LEFT JOIN medc.Appointments a ON ds.DateTime = a.AppointmentDate AND ds.DoctorID = a.DoctorID
    LEFT JOIN medc.Patients p ON a.PatientID = p.PatientID
	LEFT JOIN medc.Services s ON a.ServiceID = s.ServiceID
    WHERE ds.DoctorID = @DoctorID
    ORDER BY ds.DateTime ASC;
END;
GO
------------------------------------------------------------------------------
--добавление диагноза
CREATE OR ALTER PROCEDURE AddMedicalRecord
    @AppointmentID INT,
    @Complaint NVARCHAR(500),
    @Diagnosis NVARCHAR(500),
    @Treatment NVARCHAR(500),
    @Prescription NVARCHAR(500)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @PatientID INT;
    DECLARE @DoctorID INT;
	DECLARE @UserID INT;
	DECLARE @RoleID INT;

	-- Получаем UserID из сессии
    SELECT @UserID = CAST(SESSION_CONTEXT(N'UserID') AS INT);

    IF @UserID IS NULL
    BEGIN
        SELECT 'User not authorized in session.' AS Result;
        RETURN;
    END
     SELECT @RoleID = RoleID
    FROM medc.UsersMemoryOptimized
    WHERE UserID = @UserID;

    IF @RoleID <> 3
    BEGIN
        SELECT 'Access denied: only Doctors can add diagnosis.' AS Result;
        RETURN;
    END
    -- Проверяем, существует ли прием с указанным AppointmentID
    IF NOT EXISTS (SELECT 1 FROM medc.Appointments WHERE AppointmentID = @AppointmentID)
    BEGIN
        SELECT 'Appointment not found.' AS Result;
        RETURN;
    END

    -- Получаем PatientID и DoctorID, связанный с данным AppointmentID
    SELECT 
        @PatientID = a.PatientID,
        @DoctorID = a.DoctorID
    FROM medc.Appointments a
    WHERE a.AppointmentID = @AppointmentID;

    -- Добавляем запись в таблицу MedicalRecords
    INSERT INTO medc.MedicalRecords (AppointmentID, Complaint, Diagnosis, Treatment, Prescription)
    VALUES (@AppointmentID, @Complaint, @Diagnosis, @Treatment, @Prescription);

    -- Уведомление о успешной записи
    SELECT 'Medical record successfully added.' AS Result;
END;
GO
---------------------------------------------------------------------------------
--история приемов пациента
CREATE OR ALTER PROCEDURE GetPatientHistoryForDoctor
    @PatientID INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @UserID INT;
    DECLARE @RoleID INT;
    DECLARE @DoctorID INT;

    -- Получаем UserID из сессии
    SELECT @UserID = CAST(SESSION_CONTEXT(N'UserID') AS INT);

    IF @UserID IS NULL
    BEGIN
        SELECT 'User not authorized in session.' AS Result;
        RETURN;
    END

    -- Получаем RoleID для текущего пользователя
    SELECT @RoleID = RoleID
    FROM medc.UsersMemoryOptimized
    WHERE UserID = @UserID;

    -- Проверяем, что роль пользователя - это роль с RoleID = 3 (например, "Врач")
    IF @RoleID <> 3
    BEGIN
        SELECT 'Access denied: only Doctors can view patient history.' AS Result;
        RETURN;
    END

    -- Получаем DoctorID для текущего пользователя
    SELECT @DoctorID = DoctorID
    FROM medc.Doctors
    WHERE UserID = @UserID;

    IF @DoctorID IS NULL
    BEGIN
        SELECT 'Doctor profile not found.' AS Result;
        RETURN;
    END

    -- Получаем историю приёмов для пациента, связанного с данным врачом
    SELECT 
        a.AppointmentID,
        a.AppointmentDate,
        a.Status AS AppointmentStatus,
		s.ServiceName,
        mr.Complaint,
        mr.Diagnosis,
        mr.Treatment,
        mr.Prescription
    FROM medc.Appointments a
    LEFT JOIN medc.MedicalRecords mr ON a.AppointmentID = mr.AppointmentID
	LEFT JOIN medc.Services s ON a.ServiceID = s.ServiceID
    WHERE a.PatientID = @PatientID
      AND a.DoctorID = @DoctorID
    ORDER BY a.AppointmentDate DESC;

END;
GO
----------------------------------------------------------------------------
--добавление врача
CREATE OR ALTER PROCEDURE AddDoctor
    @FullName NVARCHAR(200),      -- Полное имя врача
    @Phone NVARCHAR(20),          -- Телефон врача
    @Category NVARCHAR(100),      -- Категория врача
    @Qualification NVARCHAR(255), -- Квалификация врача
    @Password NVARCHAR(100)       -- Пароль для пользователя
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @AdminUserID INT;
    DECLARE @RoleID INT;
    DECLARE @NewUserID INT;
    DECLARE @DoctorID INT;
    DECLARE @PasswordHash NVARCHAR(500);
    -- Получаем UserID из сессии
    SELECT @AdminUserID = CAST(SESSION_CONTEXT(N'UserID') AS INT);

    IF @AdminUserID IS NULL
    BEGIN
        SELECT 'User not authorized in session.' AS Result;
        RETURN;
    END
    SELECT @RoleID = RoleID
    FROM medc.UsersMemoryOptimized
    WHERE UserID = @AdminUserID;

    IF @RoleID <> 4
    BEGIN
        SELECT 'Access denied: only Administrators can add doctors.' AS Result;
        RETURN;
    END
    -- Проверяем, что врач с таким именем или телефоном не существует
    IF EXISTS (
        SELECT 1
        FROM medc.Doctors
        WHERE FullName = @FullName
           OR Phone = @Phone
    )
    BEGIN
        SELECT 'A doctor already exists.' AS Result;
        RETURN;
    END
    -- Хэшируем пароль
    SET @PasswordHash = CONVERT(NVARCHAR(500), HASHBYTES('SHA2_256', @Password), 2);
    -- Получаем следующий UserID (последний UserID + 1)
    SELECT @NewUserID = ISNULL(MAX(UserID), 0) + 1 FROM medc.UsersMemoryOptimized;
    -- Вставляем нового пользователя в таблицу UsersMemoryOptimized
    INSERT INTO medc.UsersMemoryOptimized (UserID, Password, PasswordHash, RoleID, RegistrationDate)
    VALUES (@NewUserID, @Password, @PasswordHash, 3, GETDATE());  -- Роль для врача = 3
    -- Проверяем, что UserID был присвоен
    IF @NewUserID IS NULL
    BEGIN
        SELECT 'Error generating UserID.' AS Result;
        RETURN;
    END
    -- Добавляем запись о враче в таблицу Doctors, DoctorID будет автоинкрементироваться
    INSERT INTO medc.Doctors (UserID, FullName, Phone, Category, Qualification)
    VALUES (@NewUserID, @FullName, @Phone, @Category, @Qualification);
    -- Получаем последний сгенерированный DoctorID (автоинкремент)
    SELECT @DoctorID = SCOPE_IDENTITY();
    -- Проверяем, что DoctorID был получен
    IF @DoctorID IS NULL
    BEGIN
        SELECT 'Error generating DoctorID.' AS Result;
        RETURN;
    END
    -- Уведомление о успешном добавлении врача
    SELECT 'Doctor successfully added.' AS Result, @DoctorID AS DoctorID, @NewUserID AS UserID;
END;
GO
----------------------------------------------------------------------------------------------
--ТРИГГЕР!!!
CREATE TRIGGER trg_AfterInsertDoctor
ON medc.Doctors
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @DoctorID INT;
    DECLARE @Date DATE = '2025-05-01';  -- Стартовая дата
    DECLARE @EndDate DATE = '2025-05-31'; -- Дата окончания
    DECLARE @ShiftStart TIME;
    DECLARE @ShiftEnd TIME;
    DECLARE @CurrentTime DATETIME;
    DECLARE @RandomValue INT;
    -- Получаем DoctorID из вставленной записи
    SELECT @DoctorID = DoctorID FROM INSERTED;
    -- Начинаем цикл по дням
    WHILE @Date <= @EndDate
    BEGIN
        -- Вставка расписания на основе чётности дня и номера врача
        IF (DAY(@Date) % 2 = 0) -- Четный день
        BEGIN
            -- Врачи с ID <= 50 работают с 9:00 до 14:00, остальные с 15:00 до 20:00
            IF @DoctorID <= 50
            BEGIN
                SET @ShiftStart = '09:00';
                SET @ShiftEnd = '14:00';
            END
            ELSE
            BEGIN
                SET @ShiftStart = '15:00';
                SET @ShiftEnd = '20:00';
            END
        END
        ELSE -- Нечетный день
        BEGIN
            -- Врачи с ID <= 50 работают с 15:00 до 20:00, остальные с 9:00 до 14:00
            IF @DoctorID <= 50
            BEGIN
                SET @ShiftStart = '15:00';
                SET @ShiftEnd = '20:00';
            END
            ELSE
            BEGIN
                SET @ShiftStart = '09:00';
                SET @ShiftEnd = '14:00';
            END
        END
        -- Вставляем расписание для каждого 30-минутного слота
        SET @CurrentTime = CAST(@Date AS DATETIME) + CAST(@ShiftStart AS DATETIME);

        WHILE CAST(@CurrentTime AS TIME) < @ShiftEnd
        BEGIN
            -- Генерируем случайное число от 1 до 100
            SET @RandomValue = ABS(CHECKSUM(NEWID())) % 100 + 1;
            -- Вставляем расписание
            INSERT INTO medc.DoctorSchedules (DoctorID, DateTime, Status)
            VALUES (
                @DoctorID,
                @CurrentTime,
                'Свободен'
            );
            -- Переходим к следующему интервалу (прибавляем 30 минут)
            SET @CurrentTime = DATEADD(MINUTE, 30, @CurrentTime);
        END
        -- Переходим к следующему дню
        SET @Date = DATEADD(DAY, 1, @Date);
    END
END;
GO

DROP TRIGGER medc.trg_AfterInsertDoctor
----------------------------------------------------------------------------
--управление расписанием врача
CREATE OR ALTER PROCEDURE AddDoctorSchedule
    @DoctorID INT,                 -- Идентификатор врача
    @DateTime DATETIME,            -- Дата и время записи
    @Status NVARCHAR(50)           -- Статус записи ('Свободен' или 'Занят')
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @AdminUserID INT;
    DECLARE @RoleID INT;

    -- Получаем UserID из сессии
    SELECT @AdminUserID = CAST(SESSION_CONTEXT(N'UserID') AS INT);

    IF @AdminUserID IS NULL
    BEGIN
        SELECT 'User not authorized in session.' AS Result;
        RETURN;
    END

    -- Проверяем, что роль пользователя - это роль с RoleID = 4 (например, "Администратор")
    SELECT @RoleID = RoleID
    FROM medc.UsersMemoryOptimized
    WHERE UserID = @AdminUserID;

    IF @RoleID <> 4
    BEGIN
        SELECT 'Access denied: only Administrators can add doctor schedules.' AS Result;
        RETURN;
    END

    -- Проверяем, что статус валидный (Свободен или Занят)
    IF @Status NOT IN ('Свободен', 'Занят')
    BEGIN
        SELECT 'Invalid status. Status must be either "Свободен" or "Занят".' AS Result;
        RETURN;
    END

    -- Проверяем, что существует врач с таким DoctorID
    IF NOT EXISTS (SELECT 1 FROM medc.Doctors WHERE DoctorID = @DoctorID)
    BEGIN
        SELECT 'Doctor not found.' AS Result;
        RETURN;
    END

    -- Вставляем запись в таблицу DoctorSchedules
    INSERT INTO medc.DoctorSchedules (DoctorID, DateTime, Status)
    VALUES (@DoctorID, @DateTime, @Status);

    -- Уведомление о успешном добавлении записи
    SELECT 'Doctor schedule successfully added.' AS Result;
END;
GO
------------------------------------------------------------------------------------
--информация о пациенте
CREATE OR ALTER PROCEDURE GetPatientInfo
    @FullName NVARCHAR(200),
    @BirthDate DATE
AS
BEGIN
    SET NOCOUNT ON;
	DECLARE @AdminUserID INT;
    DECLARE @RoleID INT;
    -- Получаем UserID из сессии
    SELECT @AdminUserID = CAST(SESSION_CONTEXT(N'UserID') AS INT);

    IF @AdminUserID IS NULL
    BEGIN
        SELECT 'User not authorized in session.' AS Result;
        RETURN;
    END
    SELECT @RoleID = RoleID
    FROM medc.UsersMemoryOptimized
    WHERE UserID = @AdminUserID;
    IF @RoleID <> 4
    BEGIN
        SELECT 'Access denied: only Administrators can get patients info.' AS Result;
        RETURN;
    END
    -- Проверка на пустые параметры
    IF @FullName IS NULL OR @BirthDate IS NULL
    BEGIN
        SELECT 'Error: Write name and date of birth ' AS Result;
        RETURN;
    END
    -- Поиск пациентов с совпадением по имени и дате рождения
    SELECT 
        p.PatientID,
        p.UserID,
        p.FullName,
        p.BirthDate,
        p.Address,
        p.Gender
    FROM 
        medc.Patients p
    LEFT JOIN 
        medc.UsersMemoryOptimized u ON p.UserID = u.UserID
    WHERE 
        p.FullName LIKE '%' + @FullName + '%'
        AND p.BirthDate = @BirthDate
    ORDER BY 
        p.FullName;
    -- Возвращаем количество найденных записей
    DECLARE @Count INT;
    SELECT @Count = COUNT(*) 
    FROM medc.Patients 
    WHERE FullName LIKE '%' + @FullName + '%' 
    AND BirthDate = @BirthDate;
    
    IF @Count = 0
    BEGIN
        SELECT 'Patient not found' AS Result;
    END
    ELSE
    BEGIN
        SELECT 'Patients found: ' + CAST(@Count AS NVARCHAR(10)) AS Result;
    END
END;
GO
--------------------------------------------------------------------------------
--расписание врача для админа
CREATE OR ALTER PROCEDURE GetDoctorFullSchedule
    @DoctorID INT = NULL,          -- Опциональный параметр ID врача
    @CategoryFilter NVARCHAR(100) = NULL  -- Фильтр по категории врача
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @AdminUserID INT;
    DECLARE @RoleID INT;
    -- Проверка прав доступа администратора
    SELECT @AdminUserID = CAST(SESSION_CONTEXT(N'UserID') AS INT);

    IF @AdminUserID IS NULL
    BEGIN
        SELECT 'User not authorized in session.' AS Result;
        RETURN;
    END
    
    SELECT @RoleID = RoleID
    FROM medc.UsersMemoryOptimized
    WHERE UserID = @AdminUserID;

    IF @RoleID <> 4
    BEGIN
        SELECT 'Access denied: only Administrators can get info' AS Result;
        RETURN;
    END
    -- Если не указан конкретный врач, показываем список врачей по категории
    IF @DoctorID IS NULL
    BEGIN
        -- Возвращаем список врачей с фильтром по категории
        SELECT 
            d.DoctorID,
            d.FullName AS DoctorName,
            d.Category AS DoctorCategory,
            d.Qualification,
            -- Количество доступных слотов
            (SELECT COUNT(*) 
             FROM medc.DoctorSchedules ds 
             WHERE ds.DoctorID = d.DoctorID 
             AND ds.Status = 'Свободен'
             AND ds.DateTime > GETDATE()) AS AvailableSlots
        FROM 
            medc.Doctors d
        WHERE 
            (@CategoryFilter IS NULL OR d.Category = @CategoryFilter)
        ORDER BY 
            d.FullName;
        
        SELECT 'Enter DoctorID to view doctor schedule.' AS Result;
        RETURN;
    END
    -- Проверяем существование врача
    IF NOT EXISTS (SELECT 1 FROM medc.Doctors WHERE DoctorID = @DoctorID)
    BEGIN
        SELECT 'Doctor not found' AS Result;
        RETURN;
    END
    -- Получаем полное расписание выбранного врача
    SELECT 
        ds.ScheduleID,
        ds.DateTime,
        ds.Status,
        -- Информация о пациенте для занятых слотов
        CASE 
            WHEN ds.Status = 'Занят' THEN 
                (SELECT TOP 1 p.FullName 
                 FROM medc.Appointments a
                 JOIN medc.Patients p ON a.PatientID = p.PatientID
                 WHERE a.DoctorID = @DoctorID 
                   AND a.AppointmentDate = ds.DateTime)
            ELSE NULL
        END AS PatientName,
        -- Информация об услуге для занятых слотов
        CASE 
            WHEN ds.Status = 'Занят' THEN 
                (SELECT TOP 1 s.ServiceName 
                 FROM medc.Appointments a
                 JOIN medc.Services s ON a.ServiceID = s.ServiceID
                 WHERE a.DoctorID = @DoctorID 
                   AND a.AppointmentDate = ds.DateTime)
            ELSE NULL
        END AS ServiceName,
        -- Информация о докторе
        d.FullName AS DoctorName,
        d.Category AS DoctorCategory,
        -- Пометка для прошедших слотов
        CASE WHEN ds.DateTime < GETDATE() THEN 'Прошедший' ELSE 'Предстоящий' END AS TimeStatus
    FROM 
        medc.DoctorSchedules ds
    JOIN
        medc.Doctors d ON ds.DoctorID = d.DoctorID
    WHERE 
        ds.DoctorID = @DoctorID
    ORDER BY 
        ds.DateTime ASC;
END;
GO
-----------------------------------------
--запись пациента на прием
CREATE OR ALTER PROCEDURE AssignAppointmentByAdmin
    @PatientID INT,
    @ScheduleID INT,
    @ServiceID INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @AdminUserID INT;
    DECLARE @RoleID INT;
    DECLARE @DoctorID INT;
    DECLARE @AppointmentDate DATETIME;
    DECLARE @CurrentStatus NVARCHAR(50);
    DECLARE @ExistingAppointmentID INT;
    SELECT @AdminUserID = CAST(SESSION_CONTEXT(N'UserID') AS INT);

    IF @AdminUserID IS NULL
    BEGIN
        SELECT 'User not authorized in session.' AS Result;
        RETURN;
    END
    SELECT @RoleID = RoleID
    FROM medc.UsersMemoryOptimized
    WHERE UserID = @AdminUserID;

    IF @RoleID <> 4
    BEGIN
        SELECT 'Access denied: only Administrators can AssignAppointment' AS Result;
        RETURN;
    END

    --Проверка существования пациента
    IF NOT EXISTS (SELECT 1 FROM medc.Patients WHERE PatientID = @PatientID)
    BEGIN
        SELECT 'Patient not found' AS Result;
        RETURN;
    END

    --Проверка существования услуги 
    IF @ServiceID IS NOT NULL AND NOT EXISTS (SELECT 1 FROM medc.Services WHERE ServiceID = @ServiceID)
    BEGIN
        SELECT 'Service not found' AS Result;
        RETURN;
    END

    -- Получаем данные о слоте расписания
    SELECT 
        @DoctorID = DoctorID,
        @AppointmentDate = DateTime,
        @CurrentStatus = Status
    FROM medc.DoctorSchedules
    WHERE ScheduleID = @ScheduleID;

    IF @CurrentStatus IS NULL
    BEGIN
        SELECT 'Schedule not found' AS Result;
        RETURN;
    END
	-- Проверка что время приема не в прошлом
	IF @AppointmentDate < GETDATE()
	BEGIN
		SELECT 'Error: You cannot book an appointment for a past time.' AS Result;
		RETURN;
	END

    IF @CurrentStatus <> 'Свободен'
    BEGIN
        SELECT 'Error: This timeslot is already taken.' AS Result;
        RETURN;
    END
    -- Проверка на существующую запись у пациента на это же время
    SELECT @ExistingAppointmentID = AppointmentID
    FROM medc.Appointments
    WHERE PatientID = @PatientID 
      AND AppointmentDate = @AppointmentDate
      AND Status NOT IN ('Отменен', 'Завершен');

    IF @ExistingAppointmentID IS NOT NULL
    BEGIN
        SELECT 'Error: The patient already has an appointment for this time.' AS Result;
        RETURN;
    END
    -- Обновляем статус расписания
    BEGIN TRY
        BEGIN TRANSACTION;
        
        UPDATE medc.DoctorSchedules
        SET Status = 'Занят'
        WHERE ScheduleID = @ScheduleID;

        -- 7. Вставляем запись в таблицу приёмов с указанием услуги
        INSERT INTO medc.Appointments 
            (PatientID, DoctorID, AppointmentDate, Status, ServiceID)
        VALUES 
            (@PatientID, @DoctorID, @AppointmentDate, N'Ожидает', @ServiceID);

        COMMIT TRANSACTION;
        
        SELECT 'Appointment successfully scheduled.' AS Result;
    END TRY
    BEGIN CATCH
        ROLLBACK TRANSACTION;
        SELECT 'Error: ' + ERROR_MESSAGE() AS Result;
    END CATCH;
END;
GO
------------------------------------------------------------------------
--анализ загруженности и количества приемов
CREATE OR ALTER PROCEDURE AnalyzeDoctorLoad
    @StartDate DATETIME,
    @EndDate DATETIME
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
    SELECT @RoleID = RoleID
    FROM medc.UsersMemoryOptimized
    WHERE UserID = @AdminUserID;

    IF @RoleID <> 4
    BEGIN
        SELECT 'Access denied: only administrators can view this report.' AS Result;
        RETURN;
    END

    -- Анализ загруженности
    SELECT
        d.DoctorID,
        d.FullName,
        COUNT(DISTINCT a.AppointmentID) AS TotalAppointments,
        COUNT(CASE WHEN s.Status = 'Свободен' THEN 1 END) AS FreeSlots,
        COUNT(CASE WHEN s.Status = 'Занят' THEN 1 END) AS BusySlots,
        CASE 
            WHEN COUNT(s.ScheduleID) = 0 THEN 'N/A'
            ELSE 
                CAST(CAST(COUNT(CASE WHEN s.Status = 'Занят' THEN 1 END) * 100.0 
                     / COUNT(s.ScheduleID) AS DECIMAL(5,2)) AS NVARCHAR(10)) + '%'
        END AS BusyPercentage
    FROM medc.Doctors d
    LEFT JOIN medc.DoctorSchedules s ON d.DoctorID = s.DoctorID
        AND s.DateTime BETWEEN @StartDate AND @EndDate
    LEFT JOIN medc.Appointments a ON d.DoctorID = a.DoctorID
        AND a.AppointmentDate BETWEEN @StartDate AND @EndDate
    GROUP BY d.DoctorID, d.FullName
    ORDER BY d.FullName;
END;
GO
---------------------------------------------------------------
--Выход пользователя
CREATE OR ALTER PROCEDURE LogoutUser
AS
BEGIN
    SET NOCOUNT ON;

    -- Сброс значения UserID в сессии
    EXEC sys.sp_set_session_context @key = N'UserID', @value = NULL;

    SELECT 'User has been logged out successfully.' AS Result;
END;
GO