--просмотр информации о медицинском центре, сортировка и фильтрация
EXEC GetServices;

EXEC GetServices @SortByPrice = 0;

EXEC GetServices @Category = 'Стоматология';

EXEC GetServices @Category = 'Стоматология', @SortByPrice = 0;

--просмотр расписания врачей
SELECT *
FROM dbo.GetDoctorSchedule()
WHERE Категория = 'Терапия'
ORDER BY Приём;

--просмотр информациии о врачах
EXEC dbo.GetDoctorsWithServices;


--авторизация под несуществующим пациентом
EXEC AuthenticateUser
    @FullName = N'Пациент 100',
    @Password = N'password110';

--регистрация
EXEC RegisterPatient
    @Password = 'passwordtest1',
    @FullName = N'Пациент Тест1',
    @BirthDate = '2010-01-01',
    @Address = N'Адрес пациента Тест',
    @Gender = N'Мужской';



----авторизация под существующим пациентом
EXEC AuthenticateUser
	 @FullName = N'Пациент Тест1',
     @Password = N'passwordtest1';

--просмотр моих приемов
EXEC GetMyAppointments;

--запись на прием (изменение расписания врачей)
SELECT *
FROM dbo.GetDoctorSchedule()
WHERE Категория = 'Стоматология'
ORDER BY Приём;

EXEC GetServices;

EXEC RegisterForAppointment
    @DoctorFullName = 'Доктор 71',
    @AppointmentTime = '2025-05-05 11:00',
    @ServiceID = 4;

--запись на прошлую дату
	EXEC RegisterForAppointment
    @DoctorFullName = N'Доктор 6',
    @AppointmentTime = '2025-05-01 18:00',
	@ServiceID = 15;

--отмена приема (изменение расписания врачей)
EXEC CancelAppointment @AppointmentID = 4539;

--выход из аккаунта
EXEC LogoutUser;



--авторизация врача
EXEC AuthenticateUser
    @FullName = N'Доктор 6',
    @Password = N'password6';

--просмотр своего расписания
EXEC GetDoctorAppointments;

--добавление диагноза
EXEC AddMedicalRecord
    @AppointmentID = 158,
    @Complaint = N'Тест',
    @Diagnosis = N'Тест',
    @Treatment = N'Тест',
    @Prescription = N'Тест';

--история приемов пациента
EXEC GetPatientHistoryForDoctor @PatientID = 54800;

EXEC LogoutUser;



--авторизация админа
EXEC AuthenticateUser
    @FullName = N'Администратор 1',
    @Password = N'password1';

--добавление врача (автодобавление расписания)
EXEC AddDoctor
    @FullName = N'Тест Доктор2',
    @Phone = N'123-456-7880',
    @Category = N'Терапия',
    @Qualification = N'Высшая категория',
    @Password = N'passwordtestdoc1';

--управление расписанием врача
EXEC AddDoctorSchedule 
    @DoctorID = 104,
    @DateTime = '2025-05-06 14:30:00', 
    @Status = 'Свободен';

--запись пациента на прием
-- Поиск по имени
EXEC GetPatientInfo
    @FullName = 'Пациент Тест1',
    @BirthDate = '2010-01-01';

EXEC GetServices;
-- Просмотр врачей определенной категории
EXEC GetDoctorFullSchedule @CategoryFilter = 'Терапия';
-- Просмотр расписания конкретного врача
EXEC GetDoctorFullSchedule @DoctorID = 5;
--запись
EXEC AssignAppointmentByAdmin
    @PatientID = 99897,
    @ScheduleID = 5042,
    @ServiceID = 7;

--анализ загруженности и количества приемов
EXEC AnalyzeDoctorLoad 
    @StartDate = '2025-05-01', 
    @EndDate = '2025-05-11';

--XML
DECLARE @xml XML;

SET @xml = 
    (SELECT *
     FROM medc.Patients
     FOR XML AUTO, ELEMENTS, ROOT('Patients'));

EXEC LoadPatientDataFromXML @XMLData = @xml;

EXEC LogoutUser;