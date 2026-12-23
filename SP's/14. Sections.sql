-- 14. Dashboard_MyUni_Sections: students and seats of each section, and the students without a section (Sections tab).
-- RowKind: Main = a section of an intake, which carries on from semester to semester; Repeat = a class made for students who
-- take a course again (it has no seat limit); None = registered students of a degree who are in no section.
-- A main section is in view when it was made for a semester in view, or one of its students is registered in one.
-- None: SectionsMade 0 means the student's intake is not split into sections (taught as one class).
-- Check the USE line names the right database. Run the whole script (SSMS: F5; DBeaver: Execute script, Alt+X).

USE SAC400;
GO

DROP PROCEDURE IF EXISTS dbo.Dashboard_MyUni_Sections;
GO
CREATE PROCEDURE dbo.Dashboard_MyUni_Sections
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
        SELECT R.StudentsId, R.DegreeId, R.RegisterInId, R.SemesterSessionId, S.BranchId,
               ROW_NUMBER() OVER (PARTITION BY R.StudentsId, R.DegreeId ORDER BY T.StartDate DESC, R.SemesterNo DESC) AS Latest
        FROM UNIStudentsRegistrations R WITH (NOLOCK)
        JOIN UNIStudents S WITH (NOLOCK) ON S.Id = R.StudentsId AND S.Status = 1
        LEFT JOIN UNIAcademicYearSemesterDetails T WITH (NOLOCK) ON T.Id = R.RegisterInId
        WHERE R.Status = 1
          AND R.DegreeId IN (SELECT Id FROM Deg)
          AND (ISNULL(@BranchId, 0) = 0 OR S.BranchId = @BranchId)
          AND (@SemesterId IS NULL OR R.RegisterInId = @SemesterId)
          AND (@AllDates = 1 OR R.RegisterInId IN (SELECT Id FROM Sem))
    ),
    SecRow AS (
        SELECT 'Main' AS RowKind, X.Id AS SectionId, X.[Name] AS Section, ST.DegreeId, ST.IntakeTermId AS SemesterId,
               CAST(NULL AS UNIQUEIDENTIFIER) AS CourseId, ST.Capacity AS Seats, ISNULL(P.Students, 0) AS Students,
               CAST(1 AS BIT) AS SectionsMade
        FROM UNI_Section X WITH (NOLOCK)
        JOIN UNI_SectionSetup ST WITH (NOLOCK) ON ST.Id = X.SetupId AND ST.MadeOn IS NOT NULL
        OUTER APPLY (SELECT COUNT(*) AS Students FROM UNI_StudentSection SS WITH (NOLOCK) WHERE SS.SectionId = X.Id) P
        WHERE X.Kind = 1
          AND ST.DegreeId IN (SELECT Id FROM Deg)
          AND (ISNULL(@BranchId, 0) = 0 OR ST.BranchId = @BranchId)
          AND (((@SemesterId IS NULL OR ST.IntakeTermId = @SemesterId) AND (@AllDates = 1 OR ST.IntakeTermId IN (SELECT Id FROM Sem)))
               OR EXISTS (SELECT 1 FROM UNI_StudentSection SS WITH (NOLOCK)
                          JOIN Reg R ON R.StudentsId = SS.StudentId AND R.DegreeId = SS.DegreeId
                          WHERE SS.SectionId = X.Id))
        UNION ALL
        SELECT 'Repeat', X.Id, X.[Name], X.DegreeId, X.RegisterInId, X.CourseId, NULL, ISNULL(P.Students, 0), CAST(1 AS BIT)
        FROM UNI_Section X WITH (NOLOCK)
        OUTER APPLY (SELECT COUNT(DISTINCT C.StudentId) AS Students FROM UNI_StudentCourseSection C WITH (NOLOCK) WHERE C.SectionId = X.Id) P
        WHERE X.Kind = 2
          AND X.DegreeId IN (SELECT Id FROM Deg)
          AND (ISNULL(@BranchId, 0) = 0 OR X.BranchId = @BranchId)
          AND (@SemesterId IS NULL OR X.RegisterInId = @SemesterId)
          AND (@AllDates = 1 OR X.RegisterInId IN (SELECT Id FROM Sem))
        UNION ALL
        -- Each student once, in the latest of their semesters in view.
        SELECT 'None', NULL, NULL, R.DegreeId, R.RegisterInId, NULL, NULL, COUNT(*), M.Made
        FROM Reg R
        CROSS APPLY (SELECT CAST(CASE WHEN EXISTS (SELECT 1 FROM UNI_SectionSetup ST WITH (NOLOCK)
                                                   WHERE ST.DegreeId = R.DegreeId AND ST.IntakeTermId = R.SemesterSessionId
                                                     AND ST.MadeOn IS NOT NULL AND (R.BranchId IS NULL OR ST.BranchId = R.BranchId))
                                      THEN 1 ELSE 0 END AS BIT) AS Made) M
        WHERE R.Latest = 1
          AND NOT EXISTS (SELECT 1 FROM UNI_StudentSection SS WITH (NOLOCK)
                          WHERE SS.StudentId = R.StudentsId AND SS.DegreeId = R.DegreeId AND SS.SectionId IS NOT NULL)
        GROUP BY R.DegreeId, R.RegisterInId, M.Made
    )
    SELECT W.RowKind, W.SectionId, W.Section, T.Id AS SemesterId, T.Code AS Semester, T.StartDate AS SemesterStart,
           G.Id AS DegreeId, G.DegreeCode, G.DegreeName AS Degree, G.Department, G.Faculty,
           C.Code AS CourseCode, C.Title AS Course, W.Seats, W.Students,
           CASE WHEN W.Seats > W.Students THEN W.Seats - W.Students ELSE 0 END AS FreeSeats, W.SectionsMade
    FROM SecRow W
    JOIN Deg G ON G.Id = W.DegreeId
    LEFT JOIN UNIAcademicYearSemesterDetails T WITH (NOLOCK) ON T.Id = W.SemesterId
    LEFT JOIN UNI_Course C WITH (NOLOCK) ON C.Id = W.CourseId
    ORDER BY G.DegreeName, W.RowKind, W.Section
    OPTION (RECOMPILE);   -- plan for the filters actually chosen
END
GO
