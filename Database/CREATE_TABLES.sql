/* =====================================================================
   CourseWork4 | Variant 7 "HR Management" | Stage 1 - Physical design
   File    : CREATE_TABLES.sql
   Purpose : Creates schemas and 38 tables (3NF) with primary keys,
             defaults and computed columns.
             FOREIGN KEY / UNIQUE / CHECK are in CREATE_CONSTRAINTS.sql.
   Run     : once, on empty HR_OLTP (after CREATE_DATABASE.sql).
   Schemas : ref (dictionaries), org (structure), hr (core HR),
             rec (recruitment), audit (change log)
   ===================================================================== */
USE HR_OLTP;
GO

IF SCHEMA_ID(N'ref')   IS NULL EXEC(N'CREATE SCHEMA ref');
IF SCHEMA_ID(N'org')   IS NULL EXEC(N'CREATE SCHEMA org');
IF SCHEMA_ID(N'hr')    IS NULL EXEC(N'CREATE SCHEMA hr');
IF SCHEMA_ID(N'rec')   IS NULL EXEC(N'CREATE SCHEMA rec');
IF SCHEMA_ID(N'audit') IS NULL EXEC(N'CREATE SCHEMA audit');
GO

/* ===================== SCHEMA ref : dictionaries ===================== */

CREATE TABLE ref.Region (
    RegionID    SMALLINT      IDENTITY(1,1) NOT NULL CONSTRAINT PK_Region PRIMARY KEY CLUSTERED,
    RegionName  NVARCHAR(60)  NOT NULL
);

CREATE TABLE ref.City (
    CityID      INT           IDENTITY(1,1) NOT NULL CONSTRAINT PK_City PRIMARY KEY CLUSTERED,
    RegionID    SMALLINT      NOT NULL,
    CityName    NVARCHAR(80)  NOT NULL
);

CREATE TABLE ref.EducationLevel (
    EducationLevelID TINYINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_EducationLevel PRIMARY KEY CLUSTERED,
    LevelName   NVARCHAR(60)  NOT NULL
);

CREATE TABLE ref.MaritalStatus (
    MaritalStatusID TINYINT  IDENTITY(1,1) NOT NULL CONSTRAINT PK_MaritalStatus PRIMARY KEY CLUSTERED,
    StatusName  NVARCHAR(40)  NOT NULL
);

CREATE TABLE ref.ContractType (
    ContractTypeID TINYINT   IDENTITY(1,1) NOT NULL CONSTRAINT PK_ContractType PRIMARY KEY CLUSTERED,
    TypeName    NVARCHAR(60)  NOT NULL,
    IsFixedTerm BIT           NOT NULL CONSTRAINT DF_ContractType_Fixed DEFAULT (0)
);

CREATE TABLE ref.VacationType (
    VacationTypeID TINYINT   IDENTITY(1,1) NOT NULL CONSTRAINT PK_VacationType PRIMARY KEY CLUSTERED,
    TypeName    NVARCHAR(80)  NOT NULL,
    IsPaid      BIT           NOT NULL CONSTRAINT DF_VacationType_Paid DEFAULT (1),
    CountsToAnnualLimit BIT   NOT NULL CONSTRAINT DF_VacationType_Limit DEFAULT (1),
    DefaultDays SMALLINT      NULL
);

CREATE TABLE ref.TerminationReason (
    TerminationReasonID TINYINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_TerminationReason PRIMARY KEY CLUSTERED,
    ReasonName  NVARCHAR(120) NOT NULL,
    LawReference NVARCHAR(50) NULL,
    IsVoluntary BIT           NOT NULL
);

CREATE TABLE ref.ChangeReason (
    ChangeReasonID TINYINT   IDENTITY(1,1) NOT NULL CONSTRAINT PK_ChangeReason PRIMARY KEY CLUSTERED,
    ReasonName  NVARCHAR(80)  NOT NULL,
    Category    VARCHAR(20)   NOT NULL   -- Hire / Transfer / Promotion / Demotion / SalaryChange / Indexation
);

CREATE TABLE ref.DisciplinaryType (
    DisciplinaryTypeID TINYINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DisciplinaryType PRIMARY KEY CLUSTERED,
    TypeName    NVARCHAR(60)  NOT NULL     -- remark / reprimand / dismissal-grade violation
);

CREATE TABLE ref.BonusType (
    BonusTypeID TINYINT      IDENTITY(1,1) NOT NULL CONSTRAINT PK_BonusType PRIMARY KEY CLUSTERED,
    TypeName    NVARCHAR(60)  NOT NULL
);

CREATE TABLE ref.Skill (
    SkillID     INT          IDENTITY(1,1) NOT NULL CONSTRAINT PK_Skill PRIMARY KEY CLUSTERED,
    SkillName   NVARCHAR(80)  NOT NULL,
    SkillGroup  NVARCHAR(40)  NULL
);

CREATE TABLE ref.Holiday (
    HolidayDate DATE          NOT NULL CONSTRAINT PK_Holiday PRIMARY KEY CLUSTERED,
    HolidayName NVARCHAR(100) NOT NULL,
    IsTransferredWorkday BIT  NOT NULL CONSTRAINT DF_Holiday_Transfer DEFAULT (0)
);

/* ===================== SCHEMA org : structure ===================== */

CREATE TABLE org.Office (
    OfficeID    SMALLINT     IDENTITY(1,1) NOT NULL CONSTRAINT PK_Office PRIMARY KEY CLUSTERED,
    OfficeName  NVARCHAR(100) NOT NULL,
    CityID      INT           NOT NULL,
    Address     NVARCHAR(200) NULL
);

CREATE TABLE org.Department (
    DepartmentID       INT    IDENTITY(1,1) NOT NULL CONSTRAINT PK_Department PRIMARY KEY CLUSTERED,
    DepartmentName     NVARCHAR(120) NOT NULL,
    ParentDepartmentID INT    NULL,          -- hierarchy (division -> department -> sector)
    OfficeID           SMALLINT NULL,
    CostCenterCode     VARCHAR(12) NULL,
    CreatedDate        DATE   NOT NULL,
    ClosedDate         DATE   NULL
);

CREATE TABLE org.Grade (
    GradeID     TINYINT      IDENTITY(1,1) NOT NULL CONSTRAINT PK_Grade PRIMARY KEY CLUSTERED,
    GradeName   NVARCHAR(40)  NOT NULL,
    MinSalary   DECIMAL(12,2) NOT NULL,
    MaxSalary   DECIMAL(12,2) NOT NULL
);

CREATE TABLE org.Position (
    PositionID  INT          IDENTITY(1,1) NOT NULL CONSTRAINT PK_Position PRIMARY KEY CLUSTERED,
    PositionTitle NVARCHAR(120) NOT NULL,
    GradeID     TINYINT      NOT NULL,
    PositionCategory NVARCHAR(40) NOT NULL,  -- management / specialist / technical / worker
    IsManagerial BIT         NOT NULL CONSTRAINT DF_Position_Mgr DEFAULT (0)
);

/* ===================== SCHEMA hr : core HR ===================== */

CREATE TABLE hr.Employee (
    EmployeeID  INT          IDENTITY(1,1) NOT NULL CONSTRAINT PK_Employee PRIMARY KEY CLUSTERED,
    TabNumber   VARCHAR(10)   NOT NULL,
    LastName    NVARCHAR(60)  NOT NULL,
    FirstName   NVARCHAR(60)  NOT NULL,
    MiddleName  NVARCHAR(60)  NULL,
    BirthDate   DATE          NOT NULL,
    Gender      CHAR(1)       NOT NULL,
    TaxID       CHAR(10)      NOT NULL,
    PassportNo  NVARCHAR(20)  NULL,
    MaritalStatusID  TINYINT  NULL,
    EducationLevelID TINYINT  NULL,
    CityID      INT           NULL,
    Address     NVARCHAR(200) NULL,
    Phone       VARCHAR(20)   NULL,
    Email       VARCHAR(120)  NULL,
    HireDate    DATE          NOT NULL,
    TerminationDate DATE      NULL,
    TerminationReasonID TINYINT NULL,
    SysStartTime DATETIME2 GENERATED ALWAYS AS ROW START HIDDEN NOT NULL,
    SysEndTime   DATETIME2 GENERATED ALWAYS AS ROW END   HIDDEN NOT NULL,
    PERIOD FOR SYSTEM_TIME (SysStartTime, SysEndTime)
) WITH (SYSTEM_VERSIONING = ON (HISTORY_TABLE = hr.EmployeeHistory));   -- temporal table (bonus feature)

CREATE TABLE hr.EmployeeEducation (
    EmployeeEducationID INT  IDENTITY(1,1) NOT NULL CONSTRAINT PK_EmployeeEducation PRIMARY KEY CLUSTERED,
    EmployeeID  INT          NOT NULL,
    EducationLevelID TINYINT NOT NULL,
    Institution NVARCHAR(150) NOT NULL,
    Specialty   NVARCHAR(120) NULL,
    GraduationYear SMALLINT  NOT NULL,
    DiplomaNo   NVARCHAR(30)  NULL
);

CREATE TABLE hr.Dependent (
    DependentID INT          IDENTITY(1,1) NOT NULL CONSTRAINT PK_Dependent PRIMARY KEY CLUSTERED,
    EmployeeID  INT          NOT NULL,
    FullName    NVARCHAR(150) NOT NULL,
    Relation    NVARCHAR(30)  NOT NULL,       -- child / spouse / parent
    BirthDate   DATE          NOT NULL
);

CREATE TABLE hr.Contract (
    ContractID  INT          IDENTITY(1,1) NOT NULL CONSTRAINT PK_Contract PRIMARY KEY CLUSTERED,
    EmployeeID  INT          NOT NULL,
    ContractTypeID TINYINT   NOT NULL,
    ContractNo  VARCHAR(20)   NOT NULL,
    StartDate   DATE          NOT NULL,
    EndDate     DATE          NULL,
    WorkRate    DECIMAL(3,2)  NOT NULL CONSTRAINT DF_Contract_Rate DEFAULT (1.00)   -- 1.00 = full time
);

/* Assignment history: which position in which department, for which period.
   Salary is NOT stored here (3NF) - see hr.SalaryHistory. */
CREATE TABLE hr.PositionHistory (
    PositionHistoryID INT    IDENTITY(1,1) NOT NULL CONSTRAINT PK_PositionHistory PRIMARY KEY CLUSTERED,
    EmployeeID  INT          NOT NULL,
    PositionID  INT          NOT NULL,
    DepartmentID INT         NOT NULL,
    StartDate   DATE         NOT NULL,
    EndDate     DATE         NULL,            -- NULL = current assignment
    OrderNumber VARCHAR(20)  NULL,
    ChangeReasonID TINYINT   NOT NULL
);

CREATE TABLE hr.SalaryHistory (
    SalaryHistoryID INT      IDENTITY(1,1) NOT NULL CONSTRAINT PK_SalaryHistory PRIMARY KEY CLUSTERED,
    EmployeeID  INT          NOT NULL,
    EffectiveFrom DATE       NOT NULL,
    EffectiveTo DATE         NULL,            -- NULL = current salary
    Salary      DECIMAL(12,2) NOT NULL,
    ChangeReasonID TINYINT   NOT NULL,
    OrderNumber VARCHAR(20)  NULL
);

CREATE TABLE hr.DepartmentHead (
    DepartmentHeadID INT     IDENTITY(1,1) NOT NULL CONSTRAINT PK_DepartmentHead PRIMARY KEY CLUSTERED,
    DepartmentID INT         NOT NULL,
    EmployeeID  INT          NOT NULL,
    StartDate   DATE         NOT NULL,
    EndDate     DATE         NULL
);

CREATE TABLE hr.VacationEntitlement (
    EntitlementID INT        IDENTITY(1,1) NOT NULL CONSTRAINT PK_VacationEntitlement PRIMARY KEY CLUSTERED,
    EmployeeID  INT          NOT NULL,
    EntitlementYear SMALLINT NOT NULL,
    VacationTypeID TINYINT   NOT NULL,
    EntitledDays SMALLINT    NOT NULL
);

CREATE TABLE hr.Vacation (
    VacationID  INT          IDENTITY(1,1) NOT NULL CONSTRAINT PK_Vacation PRIMARY KEY CLUSTERED,
    EmployeeID  INT          NOT NULL,
    VacationTypeID TINYINT   NOT NULL,
    StartDate   DATE         NOT NULL,
    EndDate     DATE         NOT NULL,
    Days        AS (DATEDIFF(DAY, StartDate, EndDate) + 1) PERSISTED,
    OrderNumber VARCHAR(20)  NULL,
    OrderDate   DATE         NULL,
    Status      VARCHAR(12)  NOT NULL CONSTRAINT DF_Vacation_Status DEFAULT ('Approved')
);

CREATE TABLE hr.SickLeave (
    SickLeaveID INT          IDENTITY(1,1) NOT NULL CONSTRAINT PK_SickLeave PRIMARY KEY CLUSTERED,
    EmployeeID  INT          NOT NULL,
    StartDate   DATE         NOT NULL,
    EndDate     DATE         NOT NULL,
    Days        AS (DATEDIFF(DAY, StartDate, EndDate) + 1) PERSISTED,
    DiagnosisCode VARCHAR(10) NULL,
    CertificateNo VARCHAR(20) NULL
);

CREATE TABLE hr.BusinessTrip (
    BusinessTripID INT       IDENTITY(1,1) NOT NULL CONSTRAINT PK_BusinessTrip PRIMARY KEY CLUSTERED,
    EmployeeID  INT          NOT NULL,
    DestinationCityID INT    NOT NULL,
    Purpose     NVARCHAR(200) NULL,
    StartDate   DATE         NOT NULL,
    EndDate     DATE         NOT NULL,
    Cost        DECIMAL(12,2) NOT NULL CONSTRAINT DF_Trip_Cost DEFAULT (0)
);

/* Monthly timesheet: one row per employee per month (large fact-like table, ~2M rows) */
CREATE TABLE hr.Timesheet (
    TimesheetID BIGINT       IDENTITY(1,1) NOT NULL CONSTRAINT PK_Timesheet PRIMARY KEY CLUSTERED,
    EmployeeID  INT          NOT NULL,
    PeriodYear  SMALLINT     NOT NULL,
    PeriodMonth TINYINT      NOT NULL,
    PlannedWorkDays TINYINT  NOT NULL,
    WorkedDays  TINYINT      NOT NULL,
    WorkedHours DECIMAL(6,2) NOT NULL,
    OvertimeHours DECIMAL(6,2) NOT NULL CONSTRAINT DF_TS_Overtime DEFAULT (0),
    VacationDays TINYINT     NOT NULL CONSTRAINT DF_TS_Vac DEFAULT (0),
    SickDays    TINYINT      NOT NULL CONSTRAINT DF_TS_Sick DEFAULT (0),
    TripDays    TINYINT      NOT NULL CONSTRAINT DF_TS_Trip DEFAULT (0),
    AbsentDays  TINYINT      NOT NULL CONSTRAINT DF_TS_Abs DEFAULT (0)
);

CREATE TABLE hr.Bonus (
    BonusID     INT          IDENTITY(1,1) NOT NULL CONSTRAINT PK_Bonus PRIMARY KEY CLUSTERED,
    EmployeeID  INT          NOT NULL,
    BonusTypeID TINYINT      NOT NULL,
    BonusDate   DATE         NOT NULL,
    Amount      DECIMAL(12,2) NOT NULL,
    OrderNumber VARCHAR(20)  NULL
);

CREATE TABLE hr.PerformanceReview (
    ReviewID    INT          IDENTITY(1,1) NOT NULL CONSTRAINT PK_PerformanceReview PRIMARY KEY CLUSTERED,
    EmployeeID  INT          NOT NULL,
    ReviewerEmployeeID INT   NOT NULL,
    ReviewYear  SMALLINT     NOT NULL,
    Score       DECIMAL(2,1) NOT NULL,        -- 1.0 .. 5.0
    Comment     NVARCHAR(400) NULL
);

CREATE TABLE hr.Training (
    TrainingID  INT          IDENTITY(1,1) NOT NULL CONSTRAINT PK_Training PRIMARY KEY CLUSTERED,
    Title       NVARCHAR(150) NOT NULL,
    Provider    NVARCHAR(100) NULL,
    DurationHours SMALLINT   NOT NULL,
    Cost        DECIMAL(12,2) NOT NULL CONSTRAINT DF_Training_Cost DEFAULT (0)
);

CREATE TABLE hr.EmployeeTraining (
    EmployeeTrainingID INT   IDENTITY(1,1) NOT NULL CONSTRAINT PK_EmployeeTraining PRIMARY KEY CLUSTERED,
    TrainingID  INT          NOT NULL,
    EmployeeID  INT          NOT NULL,
    StartDate   DATE         NOT NULL,
    EndDate     DATE         NOT NULL,
    Result      VARCHAR(12)  NOT NULL,        -- Passed / Failed / Attended
    CertificateNo VARCHAR(30) NULL
);

CREATE TABLE hr.DisciplinaryAction (
    DisciplinaryActionID INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DisciplinaryAction PRIMARY KEY CLUSTERED,
    EmployeeID  INT          NOT NULL,
    DisciplinaryTypeID TINYINT NOT NULL,
    ActionDate  DATE         NOT NULL,
    OrderNumber VARCHAR(20)  NULL,
    Reason      NVARCHAR(300) NULL
);

CREATE TABLE hr.EmployeeSkill (
    EmployeeID  INT          NOT NULL,
    SkillID     INT          NOT NULL,
    SkillLevel  TINYINT      NOT NULL,        -- 1..5
    CONSTRAINT PK_EmployeeSkill PRIMARY KEY CLUSTERED (EmployeeID, SkillID)
);

/* ===================== SCHEMA rec : recruitment ===================== */

CREATE TABLE rec.Vacancy (
    VacancyID   INT          IDENTITY(1,1) NOT NULL CONSTRAINT PK_Vacancy PRIMARY KEY CLUSTERED,
    PositionID  INT          NOT NULL,
    DepartmentID INT         NOT NULL,
    OpenDate    DATE         NOT NULL,
    CloseDate   DATE         NULL,
    SalaryFrom  DECIMAL(12,2) NULL,
    SalaryTo    DECIMAL(12,2) NULL,
    Status      VARCHAR(10)  NOT NULL CONSTRAINT DF_Vacancy_Status DEFAULT ('Open')
);

CREATE TABLE rec.Candidate (
    CandidateID INT          IDENTITY(1,1) NOT NULL CONSTRAINT PK_Candidate PRIMARY KEY CLUSTERED,
    LastName    NVARCHAR(60) NOT NULL,
    FirstName   NVARCHAR(60) NOT NULL,
    BirthDate   DATE         NULL,
    Email       VARCHAR(120) NULL,
    Phone       VARCHAR(20)  NULL
);

CREATE TABLE rec.Application (
    ApplicationID INT        IDENTITY(1,1) NOT NULL CONSTRAINT PK_Application PRIMARY KEY CLUSTERED,
    VacancyID   INT          NOT NULL,
    CandidateID INT          NOT NULL,
    ApplicationDate DATE     NOT NULL,
    Stage       VARCHAR(12)  NOT NULL,        -- Applied / Screening / Interview / Offer / Hired / Rejected
    HiredEmployeeID INT      NULL
);

/* ===================== SCHEMA audit : change log ===================== */

CREATE TABLE audit.AuditLog (
    AuditID     BIGINT       IDENTITY(1,1) NOT NULL CONSTRAINT PK_AuditLog PRIMARY KEY CLUSTERED,
    TableName   SYSNAME      NOT NULL,
    RecordID    VARCHAR(40)  NOT NULL,
    Operation   CHAR(1)      NOT NULL,        -- I / U / D
    ChangedBy   SYSNAME      NOT NULL CONSTRAINT DF_Audit_User DEFAULT (SUSER_SNAME()),
    ChangedAt   DATETIME2    NOT NULL CONSTRAINT DF_Audit_At   DEFAULT (SYSDATETIME()),
    OldValues   NVARCHAR(MAX) NULL,
    NewValues   NVARCHAR(MAX) NULL
);
GO

/* ---- Verification: expect 38 base tables + 1 history table = 39 rows ---- */
SELECT s.name AS SchemaName, COUNT(*) AS Tables
FROM sys.tables t JOIN sys.schemas s ON s.schema_id = t.schema_id
GROUP BY s.name ORDER BY s.name;
GO
