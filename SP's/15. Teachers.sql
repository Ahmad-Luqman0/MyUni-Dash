-- 15. Dashboard_MyUni_Teachers: every class with its teacher and course plan progress (Teachers tab).
-- One row per class part: a course's theory or lab, taught to one section (Section NULL = the whole class). Teacher NULL = nobody
-- is assigned. A part exists when the course has hours for it; tutorial hours belong to the theory.
-- Classes come from the sections of the registered courses; for registrations older than sections, from the courses ticked in SMS.
-- A registration with neither is not counted here: the Sections tab shows those students as without a section.
-- PlanWeeks / CoveredWeeks: weeks of the course plan the teacher wrote, and those marked as covered.
-- Check the USE line names the right database. Run the whole script (SSMS: F5; DBeaver: Execute script, Alt+X).

USE SAC400;
GO

DROP PROCEDURE IF EXISTS dbo.Dashboard_MyUni_Teachers;
GO
CREATE PROCEDURE dbo.Dashboard_MyUni_Teachers
    @CompanyId    INT              = NULL,
    @BranchId     INT              = NULL,   -- NULL or 0 = all
    @FacultyId    UNIQUEIDENTIFIER = NULL,   -- NULL = all
    @DepartmentId INT              = NULL,   -- NULL or 0 = all
    @DegreeId     UNIQUEIDENTIFIER = NULL,   -- NULL = all
    @SemesterId   UNIQUEIDENTIFIER = NULL,   -- NULL = all
    @StartDate    DATE             = NULL,   -- NULL = no limit
    @EndDate      DATE             = NULL    -- whole day included; NULL = no limit
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @From     DATE = ISNULL(@StartDate, '19000101');
    DECLARE @To       DATE = DATEADD(DAY, 1, ISNULL(@EndDate, '99991230'));
    DECLARE @AllDates BIT  = CASE WHEN @StartDate IS NULL AND @EndDate IS NULL THEN 1 ELSE 0 END;

    ;WITH Deg AS (
        SELECT UD.Id, UD.DegreeCode, UD.DegreeName, UD.Status, D.[Description] AS Department, FA.Faculty
        FROM UNIDegree UD WITH (NOLOCK)
        LEFT JOIN Departments D WITH (NOLOCK) ON D.Id = UD.DepartmentId
        OUTER APPLY (SELECT TOP 1 F.[Description] AS Faculty
                     FROM FacultyDetails FD WITH (NOLOCK)
                     JOIN Faculty F WITH (NOLOCK) ON F.FacultyGUID = FD.FacultyGUID
                     WHERE FD.DepartmentId = UD.DepartmentId
                     ORDER BY F.[Description]) FA
        WHERE UD.CompanyId = @CompanyId
          AND (@DegreeId IS NULL OR UD.Id = @DegreeId)
          AND (ISNULL(@DepartmentId, 0) = 0 OR UD.DepartmentId = @DepartmentId)
          AND (@FacultyId IS NULL OR EXISTS (SELECT 1 FROM FacultyDetails FD2 WITH (NOLOCK)
                                             WHERE FD2.DepartmentId = UD.DepartmentId AND FD2.FacultyGUID = @FacultyId))
    ),
    -- Sem: the semesters the dates select. A semester is taken to run from its start until the next semester of the
    -- company starts (or to its own end date when that is later), and the latest one has no end. So the gaps between
    -- semesters, and a semester stored with a one-day span, still belong to a semester.
    Sem AS (
        SELECT SD.Id
        FROM UNIAcademicYearSemesterDetails SD WITH (NOLOCK)
        JOIN UNIAcademicCalender AC WITH (NOLOCK) ON AC.Id = SD.AcademicCalenderId AND AC.CompanyId = @CompanyId
        OUTER APPLY (SELECT MIN(N.StartDate) AS NextStart
                     FROM UNIAcademicYearSemesterDetails N WITH (NOLOCK)
                     JOIN UNIAcademicCalender NC WITH (NOLOCK) ON NC.Id = N.AcademicCalenderId AND NC.CompanyId = @CompanyId
                     WHERE N.StartDate > SD.StartDate) NX
        WHERE SD.StartDate < @To
          AND CASE WHEN NX.NextStart IS NULL THEN CAST('99991231' AS DATE)
                   WHEN SD.EndDate > DATEADD(DAY, -1, NX.NextStart) THEN SD.EndDate
                   ELSE DATEADD(DAY, -1, NX.NextStart) END >= @From
    ),
    -- Reg: the active registrations in view, of active students.
    Reg AS (
        SELECT DISTINCT R.StudentsId, R.DegreeId, R.RegisterInId, R.SemesterNo
        FROM UNIStudentsRegistrations R WITH (NOLOCK)
        JOIN UNIStudents S WITH (NOLOCK) ON S.Id = R.StudentsId AND S.Status = 1
        WHERE R.Status = 1
          AND R.DegreeId IN (SELECT Id FROM Deg)
          AND (ISNULL(@BranchId, 0) = 0 OR S.BranchId = @BranchId)
          AND (@SemesterId IS NULL OR R.RegisterInId = @SemesterId)
          AND (@AllDates = 1 OR R.RegisterInId IN (SELECT Id FROM Sem))
    ),
    -- Placed: classes of the registered courses. State 2 (section not chosen yet) is no class.
    Placed AS (
        SELECT C.DegreeId, C.RegisterInId, C.ClassSemesterNo AS SemesterNo, C.CourseId, C.SectionId, COUNT(DISTINCT C.StudentId) AS Students
        FROM UNI_StudentCourseSection C WITH (NOLOCK)
        JOIN Reg R ON R.StudentsId = C.StudentId AND R.DegreeId = C.DegreeId AND R.RegisterInId = C.RegisterInId AND R.SemesterNo = C.SemesterNo
        WHERE C.State <> 2
        GROUP BY C.DegreeId, C.RegisterInId, C.ClassSemesterNo, C.CourseId, C.SectionId
    ),
    -- Ticked: courses ticked in SMS for a registration that has none of our rows. They make a whole class.
    Ticked AS (
        SELECT R.DegreeId, R.RegisterInId, R.SemesterNo, D.CourseId, COUNT(DISTINCT R.StudentsId) AS Students
        FROM Reg R
        JOIN UNIStudentSemesterRegistration SR WITH (NOLOCK) ON SR.StudentId = R.StudentsId AND SR.DegreeId = R.DegreeId AND SR.SemseterStatusId = R.SemesterNo
        JOIN UNIStudentSemesterRegistrationDetails D WITH (NOLOCK) ON D.StudentSemesterRegistrationId = SR.Id AND D.CourseId IS NOT NULL
        WHERE NOT EXISTS (SELECT 1 FROM UNI_StudentCourseSection C WITH (NOLOCK)
                          WHERE C.StudentId = R.StudentsId AND C.DegreeId = R.DegreeId AND C.SemesterNo = R.SemesterNo)
        GROUP BY R.DegreeId, R.RegisterInId, R.SemesterNo, D.CourseId
    ),
    Cls AS (
        SELECT DegreeId, RegisterInId, SemesterNo, CourseId, SectionId, Students FROM Placed
        UNION ALL
        SELECT T.DegreeId, T.RegisterInId, T.SemesterNo, T.CourseId, NULL, T.Students
        FROM Ticked T
        WHERE NOT EXISTS (SELECT 1 FROM Placed P WHERE P.DegreeId = T.DegreeId AND P.RegisterInId = T.RegisterInId
                                                   AND P.SemesterNo = T.SemesterNo AND P.CourseId = T.CourseId)
    )
    SELECT SEM.Id AS SemesterId, SEM.Code AS Semester, SEM.StartDate AS SemesterStart,
           G.Id AS DegreeId, G.DegreeCode, G.DegreeName AS Degree, G.Department, G.Faculty,
           K.SemesterNo, C.Id AS CourseId, C.Code AS CourseCode, C.Title AS Course, V.Part, X.[Name] AS Section, K.Students,
           TE.Id AS TeacherId, TE.[Name] AS Teacher, TE.Designation, ISNULL(PL.Weeks, 0) AS PlanWeeks, ISNULL(PL.Covered, 0) AS CoveredWeeks
    FROM Cls K
    JOIN Deg G ON G.Id = K.DegreeId
    JOIN UNI_Course C WITH (NOLOCK) ON C.Id = K.CourseId
    CROSS APPLY (SELECT 1 AS Component, 'Theory' AS Part WHERE C.TheoryCreditHours + C.TutorialCreditHours > 0
                 UNION ALL SELECT 2, 'Lab' WHERE C.LabCreditHours > 0) V
    LEFT JOIN UNIAcademicYearSemesterDetails SEM WITH (NOLOCK) ON SEM.Id = K.RegisterInId
    LEFT JOIN UNI_Section X WITH (NOLOCK) ON X.Id = K.SectionId
    LEFT JOIN UNI_TeacherCourse TC WITH (NOLOCK) ON TC.DegreeId = K.DegreeId AND TC.RegisterInId = K.RegisterInId AND TC.SemesterNo = K.SemesterNo
         AND TC.CourseId = K.CourseId AND TC.Component = V.Component
         AND (TC.SectionId = K.SectionId OR (TC.SectionId IS NULL AND K.SectionId IS NULL))
    LEFT JOIN UNI_Teacher TE WITH (NOLOCK) ON TE.Id = TC.TeacherId
    OUTER APPLY (SELECT COUNT(*) AS Weeks, SUM(CASE WHEN CP.IsCovered = 1 THEN 1 ELSE 0 END) AS Covered
                 FROM UNI_CoursePlan CP WITH (NOLOCK)
                 WHERE CP.DegreeId = K.DegreeId AND CP.RegisterInId = K.RegisterInId AND CP.SemesterNo = K.SemesterNo
                   AND CP.CourseId = K.CourseId AND CP.Component = V.Component
                   AND (CP.SectionId = K.SectionId OR (CP.SectionId IS NULL AND K.SectionId IS NULL))) PL
    ORDER BY SEM.StartDate, G.DegreeName, C.Code, X.[Name], V.Component
    OPTION (RECOMPILE);   -- plan for the filters actually chosen
END
GO
