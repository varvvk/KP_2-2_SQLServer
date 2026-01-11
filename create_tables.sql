CREATE SCHEMA medc AUTHORIZATION dbo;

CREATE TABLE medc.Roles (
    RoleID INT PRIMARY KEY IDENTITY(1,1),
    RoleName NVARCHAR(50) UNIQUE NOT NULL
);

INSERT INTO medc.Roles (RoleName) VALUES 
('Гость'),
('Пациент'),
('Врач'),
('Администратор');
---------------------------------------------------------------------

CREATE TABLE medc.UsersMemoryOptimized (
    UserID INT PRIMARY KEY NONCLUSTERED,
    Password NVARCHAR(100) NOT NULL,      
    PasswordHash NVARCHAR(500) NOT NULL,    
    RoleID INT NOT NULL,
    RegistrationDate DATETIME NOT NULL DEFAULT GETDATE()
) WITH (MEMORY_OPTIMIZED = ON, DURABILITY = SCHEMA_AND_DATA);
---------------------------------------------------------------------
DECLARE @i INT = 1;

WHILE @i <= 100000
BEGIN
    DECLARE @randomDays INT = CAST(RAND(CHECKSUM(NEWID())) * 365 AS INT);
    DECLARE @password NVARCHAR(100) = 'password' + CAST(@i AS NVARCHAR(10));
    
    INSERT INTO medc.UsersMemoryOptimized (UserID, Password, PasswordHash, RoleID, RegistrationDate)
    VALUES (
        @i,
        @password,
        CONVERT(NVARCHAR(500), HASHBYTES('SHA2_256', @password), 2), -- реальный хэш пароля
        CASE 
            WHEN @i <= 5 THEN 4
            WHEN @i <= 105 THEN 3
            ELSE 2
        END,
        DATEADD(DAY, -@randomDays, GETDATE())
    );
    
    SET @i = @i + 1;
END;
----------------------------------------------------------------------

CREATE TABLE medc.Patients (
    PatientID INT PRIMARY KEY IDENTITY(1,1),
    UserID INT UNIQUE NOT NULL,
    FullName NVARCHAR(200) NOT NULL,
    BirthDate DATE,
    Address NVARCHAR(MAX),
    Gender NVARCHAR(10)
);
--------------------------------------------------------------------------------------------
DECLARE @x INT = 106;

WHILE @x <= 100000
BEGIN
    INSERT INTO medc.Patients (UserID, FullName, BirthDate, Address, Gender)
    VALUES (
        @x,
        'Пациент ' + CAST(@x AS NVARCHAR(10)),
        DATEADD(DAY, - (ABS(CHECKSUM(NEWID())) % 20000), GETDATE()), -- случайная дата рождения за ~55 лет
        'Адрес пациента ' + CAST(@x AS NVARCHAR(10)),
        CASE WHEN @x % 2 = 0 THEN 'Мужской' ELSE 'Женский' END -- Чередуем пол
    );

    SET @x = @x + 1;
END;
------------------------------------------------------------------------------------------------

CREATE TABLE medc.Doctors (
    DoctorID INT PRIMARY KEY IDENTITY(1,1),
    UserID INT UNIQUE NOT NULL,
    FullName NVARCHAR(200) NOT NULL,
    Phone NVARCHAR(20),
    Category NVARCHAR(100) NOT NULL,
    Qualification NVARCHAR(255)
);
---------------------------------------------------------------
DECLARE @DoctorUserID INT = 6;

WHILE @DoctorUserID <= 105
BEGIN
    INSERT INTO medc.Doctors (UserID, FullName, Phone, Category, Qualification)
    VALUES (
        @DoctorUserID,
        'Доктор ' + CAST(@DoctorUserID AS NVARCHAR(10)),
        '+375 ' + CASE WHEN @DoctorUserID % 2 = 0 THEN '29' ELSE '33' END + 
        ' ' + RIGHT('0000000' + CAST(ABS(CHECKSUM(NEWID())) % 10000000 AS NVARCHAR(7)), 7),
        CASE (@DoctorUserID % 6)
            WHEN 0 THEN 'Дерматология'
            WHEN 1 THEN 'Гинекология'
            WHEN 2 THEN 'Педиатрия'
            WHEN 3 THEN 'Хирургия'
            WHEN 4 THEN 'Терапия'
            WHEN 5 THEN 'Стоматология'
        END,
        CASE 
            WHEN @DoctorUserID % 2 = 0 THEN 'Высшая категория'
            ELSE 'Первая категория'
        END
    );

    SET @DoctorUserID = @DoctorUserID + 1;
END;
-------------------------------------------------------------------------------------

CREATE TABLE medc.Administrators (
    AdministratorID INT PRIMARY KEY IDENTITY(1,1),
    UserID INT UNIQUE NOT NULL,
    FullName NVARCHAR(200) NOT NULL,
    PhoneNumber NVARCHAR(20),
    Email NVARCHAR(100)
);
-------------------------------------------------------------------------------
DECLARE @AdminUserID INT = 1;

WHILE @AdminUserID <= 5
BEGIN
    INSERT INTO medc.Administrators (UserID, FullName, PhoneNumber, Email)
    VALUES (
        @AdminUserID,
        'Администратор ' + CAST(@AdminUserID AS NVARCHAR(10)),
        '+375 ' + CASE WHEN @AdminUserID % 2 = 0 THEN '29' ELSE '33' END + 
        ' ' + RIGHT('0000000' + CAST(ABS(CHECKSUM(NEWID())) % 10000000 AS NVARCHAR(7)), 7),
        'admin' + CAST(@AdminUserID AS NVARCHAR(10)) + '@clinic.com'
    );

    SET @AdminUserID = @AdminUserID + 1;
END;
---------------------------------------------------------------------

CREATE TABLE medc.Services (
    ServiceID INT PRIMARY KEY IDENTITY(1,1),
    ServiceName NVARCHAR(200) NOT NULL,
    Category NVARCHAR(100) NOT NULL,
    Description NVARCHAR(500),
    Price DECIMAL(10, 2) NOT NULL
);

INSERT INTO medc.Services (ServiceName, Category, Description, Price)
VALUES
('Лечение кариеса', 'Стоматология', 'Пломбирование зуба с использованием современных материалов.', 80.00),
('Удаление зуба', 'Стоматология', 'Безболезненное удаление зуба под местной анестезией.', 100.00),
('Имплантация зуба', 'Стоматология', 'Установка зубного импланта премиум-класса.', 1200.00),
('Чистка зубов', 'Стоматология', 'Профессиональная чистка зубов и удаление зубного налета.', 70.00),
('Отбеливание зубов', 'Стоматология', 'Безопасное отбеливание зубов лазером.', 250.00),

('Прием терапевта', 'Терапия', 'Первичный прием врача-терапевта.', 50.00),
('ЭКГ', 'Терапия', 'Снятие электрокардиограммы с расшифровкой.', 35.00),
('Консультация по анализам', 'Терапия', 'Разъяснение результатов лабораторных исследований.', 40.00),

('Удаление аппендицита', 'Хирургия', 'Оперативное удаление воспаленного аппендикса.', 3000.00),
('Хирургическая обработка раны', 'Хирургия', 'Профессиональная обработка и ушивание раны.', 500.00),

('Прием педиатра', 'Педиатрия', 'Осмотр ребенка врачом-педиатром.', 60.00),
('Вакцинация детей', 'Педиатрия', 'Проведение обязательной вакцинации.', 90.00),

('Прием гинеколога', 'Гинекология', 'Консультация врача-гинеколога.', 75.00),
('УЗИ органов малого таза', 'Гинекология', 'Ультразвуковое исследование органов малого таза.', 110.00),

('Консультация дерматолога', 'Дерматология', 'Осмотр и консультация по кожным заболеваниям.', 65.00),
('Удаление новообразования', 'Дерматология', 'Удаление родинки или папилломы.', 200.00);
----------------------------------------------------------------------------------------------------------

CREATE TABLE medc.DoctorSchedules (
    ScheduleID INT PRIMARY KEY IDENTITY(1,1),
    DoctorID INT NOT NULL FOREIGN KEY REFERENCES medc.Doctors(DoctorID) ON DELETE CASCADE,
    DateTime DATETIME NOT NULL,
    Status NVARCHAR(50) CHECK (Status IN ('Свободен', 'Занят')) NOT NULL
);
------------------------------------------------------------------
DECLARE @Date DATE = '2025-05-01'; 
DECLARE @EndDate DATE = '2025-05-31'; 
DECLARE @DoctorID INT;
DECLARE @ShiftStart TIME;
DECLARE @ShiftEnd TIME;
DECLARE @CurrentTime DATETIME;
DECLARE @RandomValue INT;

WHILE @Date <= @EndDate
BEGIN
    SET @DoctorID = 1;

    WHILE @DoctorID <= 100
    BEGIN
        -- Определяем смену в зависимости от четности дня и номера доктора
        IF (DAY(@Date) % 2 = 0) -- Четный день
        BEGIN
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

            INSERT INTO medc.DoctorSchedules (DoctorID, DateTime, Status)
            VALUES (
                @DoctorID,
                @CurrentTime,
                CASE 
                    WHEN @RandomValue <= 15 THEN 'Занят' -- 15% вероятность занятости
                    ELSE 'Свободен'
                END
            );

            SET @CurrentTime = DATEADD(MINUTE, 30, @CurrentTime);
        END

        SET @DoctorID = @DoctorID + 1;
    END

    SET @Date = DATEADD(DAY, 1, @Date);
END;
-----------------------------------------------------------------------------------
CREATE TABLE medc.Appointments (
    AppointmentID INT PRIMARY KEY IDENTITY(1,1),
    PatientID INT NOT NULL FOREIGN KEY REFERENCES medc.Patients(PatientID) ON DELETE CASCADE,
    DoctorID INT NOT NULL FOREIGN KEY REFERENCES medc.Doctors(DoctorID) ON DELETE CASCADE,
    AppointmentDate DATETIME NOT NULL,
	ServiceID INT NOT NULL FOREIGN KEY REFERENCES medc.Services(ServiceID),
    Status NVARCHAR(50) CHECK (Status IN ('Ожидает', 'Завершен', 'Отменен')) NOT NULL
);
-----------------------------------------------------------------------------------------------------
DECLARE @PatientCount INT;
SELECT @PatientCount = COUNT(*) FROM medc.Patients;

DECLARE @PatientID INT;
DECLARE @DocID INT;
DECLARE @AppointmentDate DATETIME;
DECLARE @RandomStatus NVARCHAR(50);
DECLARE @ServiceID INT;
DECLARE @DoctorCategory NVARCHAR(100);

DECLARE AppointmentCursor CURSOR FOR
SELECT DoctorID, DateTime
FROM medc.DoctorSchedules
WHERE Status = 'Занят';

OPEN AppointmentCursor;
FETCH NEXT FROM AppointmentCursor INTO @DocID, @AppointmentDate;

WHILE @@FETCH_STATUS = 0
BEGIN
    -- Случайный PatientID от 1 до @PatientCount
    SET @PatientID = (SELECT PatientID FROM medc.Patients
                      WHERE PatientID BETWEEN 1 AND @PatientCount
                      ORDER BY NEWID()
                      OFFSET 0 ROWS FETCH NEXT 1 ROWS ONLY);

    -- Получаем категорию врача
    SET @DoctorCategory = (SELECT Category FROM medc.Doctors WHERE DoctorID = @DocID);

    -- Генерируем случайный статус встречи
    DECLARE @Random INT = ABS(CHECKSUM(NEWID())) % 100;

    -- Определяем статус и услугу в зависимости от даты
    IF @AppointmentDate <= GETDATE()  -- Для прошедших дат
    BEGIN
        SET @RandomStatus = CASE 
                                WHEN @Random < 60 THEN 'Завершен' -- 60% шанса
                                ELSE 'Отменен' -- 40% шанса
                            END;
    END
    ELSE  -- Для будущих дат
    BEGIN
        SET @RandomStatus = 'Ожидает'; -- Все будущие приёмы ожидают
    END

    -- Выбираем ServiceID в зависимости от категории врача
    SET @ServiceID = (SELECT ServiceID FROM medc.Services
                      WHERE Category = @DoctorCategory
                      ORDER BY NEWID()
                      OFFSET 0 ROWS FETCH NEXT 1 ROWS ONLY); 

    -- Вставка в таблицу Appointments
    INSERT INTO medc.Appointments (PatientID, DoctorID, AppointmentDate, ServiceID, Status)
    VALUES (@PatientID, @DocID, @AppointmentDate, @ServiceID, @RandomStatus);

    FETCH NEXT FROM AppointmentCursor INTO @DocID, @AppointmentDate;
END

CLOSE AppointmentCursor;
DEALLOCATE AppointmentCursor;
---------------------------------------------------------------------------------------------

CREATE TABLE medc.MedicalRecords (
    RecordID INT PRIMARY KEY IDENTITY(1,1),
    AppointmentID INT NOT NULL FOREIGN KEY REFERENCES medc.Appointments(AppointmentID) ON DELETE CASCADE,
    Complaint NVARCHAR(500),
    Diagnosis NVARCHAR(500),
    Treatment NVARCHAR(500),
    Prescription NVARCHAR(500)
);
----------------------------------------------------------------------------------------------------
DECLARE @AppointmentID INT;
DECLARE @DoctorSpecialty NVARCHAR(100);
DECLARE @Complaint NVARCHAR(500);
DECLARE @Diagnosis NVARCHAR(500);
DECLARE @Treatment NVARCHAR(500);
DECLARE @Prescription NVARCHAR(500);

DECLARE AppointmentCursor CURSOR FOR
SELECT A.AppointmentID, D.Category
FROM medc.Appointments A
JOIN medc.Doctors D ON A.DoctorID = D.DoctorID
WHERE A.Status = 'Завершен';

OPEN AppointmentCursor;
FETCH NEXT FROM AppointmentCursor INTO @AppointmentID, @DoctorSpecialty;

WHILE @@FETCH_STATUS = 0
BEGIN
    -- Выбираем данные в зависимости от специализации
    IF @DoctorSpecialty = 'Дерматолог'
    BEGIN
        SET @Complaint = 'Сыпь и зуд кожи';
        SET @Diagnosis = 'Атопический дерматит';
        SET @Treatment = 'Местная терапия кремами';
        SET @Prescription = 'Глюкокортикостероидный крем';
    END
    ELSE IF @DoctorSpecialty = 'Гинеколог'
    BEGIN
        SET @Complaint = 'Боли внизу живота';
        SET @Diagnosis = 'Эндометрит';
        SET @Treatment = 'Антибактериальная терапия';
        SET @Prescription = 'Антибиотики широкого спектра';
    END
    ELSE IF @DoctorSpecialty = 'Педиатр'
    BEGIN
        SET @Complaint = 'Кашель и насморк у ребёнка';
        SET @Diagnosis = 'ОРВИ';
        SET @Treatment = 'Обильное питье, жаропонижающие';
        SET @Prescription = 'Парацетамол, капли в нос';
    END
    ELSE IF @DoctorSpecialty = 'Хирург'
    BEGIN
        SET @Complaint = 'Боль в области живота';
        SET @Diagnosis = 'Острый аппендицит';
        SET @Treatment = 'Хирургическое удаление аппендикса';
        SET @Prescription = 'Антибиотики после операции';
    END
    ELSE IF @DoctorSpecialty = 'Терапевт'
    BEGIN
        SET @Complaint = 'Повышенное давление';
        SET @Diagnosis = 'Артериальная гипертензия';
        SET @Treatment = 'Антигипертензивная терапия';
        SET @Prescription = 'Ингибиторы АПФ';
    END
    ELSE IF @DoctorSpecialty = 'Стоматолог'
    BEGIN
        SET @Complaint = 'Боль в зубе';
        SET @Diagnosis = 'Кариес зуба';
        SET @Treatment = 'Пломбирование зуба';
        SET @Prescription = 'Обезболивающие препараты';
    END
    ELSE
    BEGIN
        -- На случай неизвестной специальности
        SET @Complaint = 'Общие жалобы';
        SET @Diagnosis = 'Общее заболевание';
        SET @Treatment = 'Общая терапия';
        SET @Prescription = 'Общие лекарства';
    END
    -- Вставка записи в MedicalRecords
    INSERT INTO medc.MedicalRecords (AppointmentID, Complaint, Diagnosis, Treatment, Prescription)
    VALUES (@AppointmentID, @Complaint, @Diagnosis, @Treatment, @Prescription);

    FETCH NEXT FROM AppointmentCursor INTO @AppointmentID, @DoctorSpecialty;
END

CLOSE AppointmentCursor;
DEALLOCATE AppointmentCursor;