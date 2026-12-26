/* =====================================================================
   CourseWork4 | Variant 7 "HR Management" | Stage 1 - Physical design
   File    : CREATE_CONSTRAINTS.sql
   Purpose : UNIQUE, FOREIGN KEY and CHECK constraints (declarative
             business rules). Complex rules (no overlapping periods,
             salary range, vacation limit) go to CREATE_TRIGGERS.sql.
   Run     : after CREATE_TABLES.sql, BEFORE loading data.
   ===================================================================== */
USE HR_OLTP;
GO

/* ============================ UNIQUE ============================ */
ALTER TABLE ref.Region          ADD CONSTRAINT UQ_Region_Name         UNIQUE (RegionName);
ALTER TABLE ref.City            ADD CONSTRAINT UQ_City_Region_Name    UNIQUE (RegionID, CityName);
ALTER TABLE ref.EducationLevel  ADD CONSTRAINT UQ_EducationLevel_Name UNIQUE (LevelName);
ALTER TABLE ref.MaritalStatus   ADD CONSTRAINT UQ_MaritalStatus_Name  UNIQUE (StatusName);
ALTER TABLE ref.ContractType    ADD CONSTRAINT UQ_ContractType_Name   UNIQUE (TypeName);
ALTER TABLE ref.VacationType    ADD CONSTRAINT UQ_VacationType_Name   UNIQUE (TypeName);
ALTER TABLE ref.TerminationReason ADD CONSTRAINT UQ_TermReason_Name   UNIQUE (ReasonName);
ALTER TABLE ref.ChangeReason    ADD CONSTRAINT UQ_ChangeReason_Name   UNIQUE (ReasonName);
ALTER TABLE ref.DisciplinaryType ADD CONSTRAINT UQ_DiscType_Name      UNIQUE (TypeName);
ALTER TABLE ref.BonusType       ADD CONSTRAINT UQ_BonusType_Name      UNIQUE (TypeName);
ALTER TABLE ref.Skill           ADD CONSTRAINT UQ_Skill_Name          UNIQUE (SkillName);
ALTER TABLE org.Grade           ADD CONSTRAINT UQ_Grade_Name          UNIQUE (GradeName);
ALTER TABLE org.Position        ADD CONSTRAINT UQ_Position_Title      UNIQUE (PositionTitle);
ALTER TABLE org.Department      ADD CONSTRAINT UQ_Department_Name_Parent UNIQUE (DepartmentName, ParentDepartmentID);
ALTER TABLE hr.Employee         ADD CONSTRAINT UQ_Employee_TabNumber  UNIQUE (TabNumber);
ALTER TABLE hr.Employee         ADD CONSTRAINT UQ_Employee_TaxID      UNIQUE (TaxID);
ALTER TABLE hr.Contract         ADD CONSTRAINT UQ_Contract_No         UNIQUE (ContractNo);
ALTER TABLE hr.VacationEntitlement ADD CONSTRAINT UQ_Entitlement      UNIQUE (EmployeeID, EntitlementYear, VacationTypeID);
ALTER TABLE hr.Timesheet        ADD CONSTRAINT UQ_Timesheet_Period    UNIQUE (EmployeeID, PeriodYear, PeriodMonth);
ALTER TABLE hr.PerformanceReview ADD CONSTRAINT UQ_Review_Year        UNIQUE (EmployeeID, ReviewYear);
ALTER TABLE hr.EmployeeTraining ADD CONSTRAINT UQ_EmpTraining         UNIQUE (TrainingID, EmployeeID, StartDate);
ALTER TABLE rec.Application     ADD CONSTRAINT UQ_Application         UNIQUE (VacancyID, CandidateID);
GO

/* ========================== FOREIGN KEYS ========================== */
ALTER TABLE ref.City          ADD CONSTRAINT FK_City_Region           FOREIGN KEY (RegionID)          REFERENCES ref.Region(RegionID);
ALTER TABLE org.Office        ADD CONSTRAINT FK_Office_City           FOREIGN KEY (CityID)            REFERENCES ref.City(CityID);
ALTER TABLE org.Department    ADD CONSTRAINT FK_Department_Parent     FOREIGN KEY (ParentDepartmentID) REFERENCES org.Department(DepartmentID);
ALTER TABLE org.Department    ADD CONSTRAINT FK_Department_Office     FOREIGN KEY (OfficeID)          REFERENCES org.Office(OfficeID);
ALTER TABLE org.Position      ADD CONSTRAINT FK_Position_Grade        FOREIGN KEY (GradeID)           REFERENCES org.Grade(GradeID);

ALTER TABLE hr.Employee       ADD CONSTRAINT FK_Employee_Marital      FOREIGN KEY (MaritalStatusID)   REFERENCES ref.MaritalStatus(MaritalStatusID);
ALTER TABLE hr.Employee       ADD CONSTRAINT FK_Employee_Education    FOREIGN KEY (EducationLevelID)  REFERENCES ref.EducationLevel(EducationLevelID);
ALTER TABLE hr.Employee       ADD CONSTRAINT FK_Employee_City         FOREIGN KEY (CityID)            REFERENCES ref.City(CityID);
ALTER TABLE hr.Employee       ADD CONSTRAINT FK_Employee_TermReason   FOREIGN KEY (TerminationReasonID) REFERENCES ref.TerminationReason(TerminationReasonID);
ALTER TABLE hr.EmployeeEducation ADD CONSTRAINT FK_EmpEdu_Employee    FOREIGN KEY (EmployeeID)        REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.EmployeeEducation ADD CONSTRAINT FK_EmpEdu_Level       FOREIGN KEY (EducationLevelID)  REFERENCES ref.EducationLevel(EducationLevelID);
ALTER TABLE hr.Dependent      ADD CONSTRAINT FK_Dependent_Employee    FOREIGN KEY (EmployeeID)        REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.Contract       ADD CONSTRAINT FK_Contract_Employee     FOREIGN KEY (EmployeeID)        REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.Contract       ADD CONSTRAINT FK_Contract_Type         FOREIGN KEY (ContractTypeID)    REFERENCES ref.ContractType(ContractTypeID);
ALTER TABLE hr.PositionHistory ADD CONSTRAINT FK_PosHist_Employee     FOREIGN KEY (EmployeeID)        REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.PositionHistory ADD CONSTRAINT FK_PosHist_Position     FOREIGN KEY (PositionID)        REFERENCES org.Position(PositionID);
ALTER TABLE hr.PositionHistory ADD CONSTRAINT FK_PosHist_Department   FOREIGN KEY (DepartmentID)      REFERENCES org.Department(DepartmentID);
ALTER TABLE hr.PositionHistory ADD CONSTRAINT FK_PosHist_Reason       FOREIGN KEY (ChangeReasonID)    REFERENCES ref.ChangeReason(ChangeReasonID);
ALTER TABLE hr.SalaryHistory  ADD CONSTRAINT FK_SalHist_Employee      FOREIGN KEY (EmployeeID)        REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.SalaryHistory  ADD CONSTRAINT FK_SalHist_Reason        FOREIGN KEY (ChangeReasonID)    REFERENCES ref.ChangeReason(ChangeReasonID);
ALTER TABLE hr.DepartmentHead ADD CONSTRAINT FK_DeptHead_Department   FOREIGN KEY (DepartmentID)      REFERENCES org.Department(DepartmentID);
ALTER TABLE hr.DepartmentHead ADD CONSTRAINT FK_DeptHead_Employee     FOREIGN KEY (EmployeeID)        REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.VacationEntitlement ADD CONSTRAINT FK_Entitle_Employee FOREIGN KEY (EmployeeID)        REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.VacationEntitlement ADD CONSTRAINT FK_Entitle_Type     FOREIGN KEY (VacationTypeID)    REFERENCES ref.VacationType(VacationTypeID);
ALTER TABLE hr.Vacation       ADD CONSTRAINT FK_Vacation_Employee     FOREIGN KEY (EmployeeID)        REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.Vacation       ADD CONSTRAINT FK_Vacation_Type         FOREIGN KEY (VacationTypeID)    REFERENCES ref.VacationType(VacationTypeID);
ALTER TABLE hr.SickLeave      ADD CONSTRAINT FK_SickLeave_Employee    FOREIGN KEY (EmployeeID)        REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.BusinessTrip   ADD CONSTRAINT FK_Trip_Employee         FOREIGN KEY (EmployeeID)        REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.BusinessTrip   ADD CONSTRAINT FK_Trip_City             FOREIGN KEY (DestinationCityID) REFERENCES ref.City(CityID);
ALTER TABLE hr.Timesheet      ADD CONSTRAINT FK_Timesheet_Employee    FOREIGN KEY (EmployeeID)        REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.Bonus          ADD CONSTRAINT FK_Bonus_Employee        FOREIGN KEY (EmployeeID)        REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.Bonus          ADD CONSTRAINT FK_Bonus_Type            FOREIGN KEY (BonusTypeID)       REFERENCES ref.BonusType(BonusTypeID);
ALTER TABLE hr.PerformanceReview ADD CONSTRAINT FK_Review_Employee    FOREIGN KEY (EmployeeID)        REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.PerformanceReview ADD CONSTRAINT FK_Review_Reviewer    FOREIGN KEY (ReviewerEmployeeID) REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.EmployeeTraining ADD CONSTRAINT FK_EmpTrain_Training   FOREIGN KEY (TrainingID)        REFERENCES hr.Training(TrainingID);
ALTER TABLE hr.EmployeeTraining ADD CONSTRAINT FK_EmpTrain_Employee   FOREIGN KEY (EmployeeID)        REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.DisciplinaryAction ADD CONSTRAINT FK_Disc_Employee     FOREIGN KEY (EmployeeID)        REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.DisciplinaryAction ADD CONSTRAINT FK_Disc_Type         FOREIGN KEY (DisciplinaryTypeID) REFERENCES ref.DisciplinaryType(DisciplinaryTypeID);
ALTER TABLE hr.EmployeeSkill  ADD CONSTRAINT FK_EmpSkill_Employee     FOREIGN KEY (EmployeeID)        REFERENCES hr.Employee(EmployeeID);
ALTER TABLE hr.EmployeeSkill  ADD CONSTRAINT FK_EmpSkill_Skill        FOREIGN KEY (SkillID)           REFERENCES ref.Skill(SkillID);

ALTER TABLE rec.Vacancy       ADD CONSTRAINT FK_Vacancy_Position      FOREIGN KEY (PositionID)        REFERENCES org.Position(PositionID);
ALTER TABLE rec.Vacancy       ADD CONSTRAINT FK_Vacancy_Department    FOREIGN KEY (DepartmentID)      REFERENCES org.Department(DepartmentID);
ALTER TABLE rec.Application   ADD CONSTRAINT FK_Application_Vacancy   FOREIGN KEY (VacancyID)         REFERENCES rec.Vacancy(VacancyID);
ALTER TABLE rec.Application   ADD CONSTRAINT FK_Application_Candidate FOREIGN KEY (CandidateID)       REFERENCES rec.Candidate(CandidateID);
ALTER TABLE rec.Application   ADD CONSTRAINT FK_Application_Employee  FOREIGN KEY (HiredEmployeeID)   REFERENCES hr.Employee(EmployeeID);
GO

/* ============================== CHECK ============================== */
-- org
ALTER TABLE org.Grade      ADD CONSTRAINT CK_Grade_Salary    CHECK (MinSalary > 0 AND MaxSalary >= MinSalary);
ALTER TABLE org.Department ADD CONSTRAINT CK_Dept_Dates      CHECK (ClosedDate IS NULL OR ClosedDate >= CreatedDate);
ALTER TABLE org.Department ADD CONSTRAINT CK_Dept_NotOwnParent CHECK (ParentDepartmentID IS NULL OR ParentDepartmentID <> DepartmentID);

-- hr.Employee
ALTER TABLE hr.Employee ADD CONSTRAINT CK_Employee_Gender    CHECK (Gender IN ('M','F'));
ALTER TABLE hr.Employee ADD CONSTRAINT CK_Employee_TaxID     CHECK (TaxID NOT LIKE '%[^0-9]%');
ALTER TABLE hr.Employee ADD CONSTRAINT CK_Employee_Email     CHECK (Email IS NULL OR Email LIKE '_%@_%._%');
ALTER TABLE hr.Employee ADD CONSTRAINT CK_Employee_MinAge    CHECK (DATEADD(YEAR, 16, BirthDate) <= HireDate);   -- at least 16 at hire
ALTER TABLE hr.Employee ADD CONSTRAINT CK_Employee_TermDate  CHECK (TerminationDate IS NULL OR TerminationDate >= HireDate);
ALTER TABLE hr.Employee ADD CONSTRAINT CK_Employee_TermPair  CHECK ((TerminationDate IS NULL AND TerminationReasonID IS NULL)
                                                                 OR (TerminationDate IS NOT NULL AND TerminationReasonID IS NOT NULL));

-- hr periods and amounts
ALTER TABLE hr.EmployeeEducation ADD CONSTRAINT CK_EmpEdu_Year CHECK (GraduationYear BETWEEN 1950 AND 2100);
ALTER TABLE hr.Contract         ADD CONSTRAINT CK_Contract_Dates CHECK (EndDate IS NULL OR EndDate >= StartDate);
ALTER TABLE hr.Contract         ADD CONSTRAINT CK_Contract_Rate  CHECK (WorkRate > 0 AND WorkRate <= 1);
ALTER TABLE hr.PositionHistory  ADD CONSTRAINT CK_PosHist_Dates  CHECK (EndDate IS NULL OR EndDate >= StartDate);
ALTER TABLE hr.SalaryHistory    ADD CONSTRAINT CK_SalHist_Dates  CHECK (EffectiveTo IS NULL OR EffectiveTo >= EffectiveFrom);
ALTER TABLE hr.SalaryHistory    ADD CONSTRAINT CK_SalHist_Amount CHECK (Salary > 0);
ALTER TABLE hr.DepartmentHead   ADD CONSTRAINT CK_DeptHead_Dates CHECK (EndDate IS NULL OR EndDate >= StartDate);
ALTER TABLE hr.VacationEntitlement ADD CONSTRAINT CK_Entitle_Days CHECK (EntitledDays BETWEEN 0 AND 366);
ALTER TABLE hr.Vacation         ADD CONSTRAINT CK_Vacation_Dates  CHECK (EndDate >= StartDate);
ALTER TABLE hr.Vacation         ADD CONSTRAINT CK_Vacation_Status CHECK (Status IN ('Planned','Approved','Taken','Cancelled'));
ALTER TABLE hr.SickLeave        ADD CONSTRAINT CK_Sick_Dates      CHECK (EndDate >= StartDate);
ALTER TABLE hr.BusinessTrip     ADD CONSTRAINT CK_Trip_Dates      CHECK (EndDate >= StartDate);
ALTER TABLE hr.BusinessTrip     ADD CONSTRAINT CK_Trip_Cost       CHECK (Cost >= 0);
ALTER TABLE hr.Timesheet        ADD CONSTRAINT CK_TS_Month        CHECK (PeriodMonth BETWEEN 1 AND 12);
ALTER TABLE hr.Timesheet        ADD CONSTRAINT CK_TS_Year         CHECK (PeriodYear BETWEEN 1990 AND 2100);
ALTER TABLE hr.Timesheet        ADD CONSTRAINT CK_TS_Hours        CHECK (WorkedHours >= 0 AND OvertimeHours >= 0);
ALTER TABLE hr.Timesheet        ADD CONSTRAINT CK_TS_Days         CHECK (WorkedDays + VacationDays + SickDays + TripDays + AbsentDays <= 31);
ALTER TABLE hr.Bonus            ADD CONSTRAINT CK_Bonus_Amount    CHECK (Amount > 0);
ALTER TABLE hr.PerformanceReview ADD CONSTRAINT CK_Review_Score   CHECK (Score BETWEEN 1.0 AND 5.0);
ALTER TABLE hr.PerformanceReview ADD CONSTRAINT CK_Review_Self    CHECK (EmployeeID <> ReviewerEmployeeID);
ALTER TABLE hr.Training         ADD CONSTRAINT CK_Training_Hours  CHECK (DurationHours > 0 AND Cost >= 0);
ALTER TABLE hr.EmployeeTraining ADD CONSTRAINT CK_EmpTrain_Dates  CHECK (EndDate >= StartDate);
ALTER TABLE hr.EmployeeTraining ADD CONSTRAINT CK_EmpTrain_Result CHECK (Result IN ('Passed','Failed','Attended'));
ALTER TABLE hr.EmployeeSkill    ADD CONSTRAINT CK_EmpSkill_Level  CHECK (SkillLevel BETWEEN 1 AND 5);

-- rec / audit / ref
ALTER TABLE rec.Vacancy         ADD CONSTRAINT CK_Vacancy_Dates   CHECK (CloseDate IS NULL OR CloseDate >= OpenDate);
ALTER TABLE rec.Vacancy         ADD CONSTRAINT CK_Vacancy_Salary  CHECK (SalaryFrom IS NULL OR SalaryTo IS NULL OR SalaryTo >= SalaryFrom);
ALTER TABLE rec.Vacancy         ADD CONSTRAINT CK_Vacancy_Status  CHECK (Status IN ('Open','Closed','Cancelled'));
ALTER TABLE rec.Application     ADD CONSTRAINT CK_Application_Stage CHECK (Stage IN ('Applied','Screening','Interview','Offer','Hired','Rejected'));
ALTER TABLE rec.Application     ADD CONSTRAINT CK_Application_Hired CHECK ((Stage = 'Hired' AND HiredEmployeeID IS NOT NULL) OR (Stage <> 'Hired' AND HiredEmployeeID IS NULL));
ALTER TABLE audit.AuditLog      ADD CONSTRAINT CK_Audit_Operation CHECK (Operation IN ('I','U','D'));
ALTER TABLE ref.ChangeReason    ADD CONSTRAINT CK_ChangeReason_Cat CHECK (Category IN ('Hire','Transfer','Promotion','Demotion','SalaryChange','Indexation'));
GO

/* ---- Verification (take a screenshot) ---- */
SELECT 'FOREIGN KEY' AS ConstraintType, COUNT(*) AS Cnt FROM sys.foreign_keys
UNION ALL SELECT 'CHECK',  COUNT(*) FROM sys.check_constraints
UNION ALL SELECT 'UNIQUE', COUNT(*) FROM sys.key_constraints WHERE type = 'UQ'
UNION ALL SELECT 'PRIMARY KEY', COUNT(*) FROM sys.key_constraints WHERE type = 'PK';
GO
