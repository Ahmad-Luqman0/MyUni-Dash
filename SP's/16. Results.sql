-- 16. Dashboard_MyUni_Results: final grades of each class: waiting for approval, published, passed and failed (Results tab).
-- One row per class part (a course's theory or lab, of one section; Section NULL = the whole class) that has grades or was submitted.
-- State: Waiting = submitted by the teacher and not published since; Sent back = returned to the teacher; Published; Draft = grades
-- typed, nothing submitted or published. Waiting follows the same rule as the office's Grades badge.
-- Passed and Failed count published grades only, by the grade scale.
-- Check the USE line names the right database. Run the whole script (SSMS: F5; DBeaver: Execute script, Alt+X).

USE SAC400;
GO

DROP PROCEDURE IF EXISTS dbo.Dashboard_MyUni_Results;
GO
CREATE PROCEDURE dbo.Dashboard_MyUni_Results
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
    -- Mark: every grade with the section it belongs to: the one on the course's row, else the student's main section.
    Mark AS (
        SELECT M.StudentId, M.DegreeId, M.RegisterInId, M.SemesterNo, M.CourseId, M.Component, M.IsPublished, M.PublishedTime,
               CASE WHEN M.IsPublished = 0 THEN ISNULL(M.UpdatedTime, M.CreatedTime) ELSE M.PublishedTime END AS ChangedTime,
               ISNULL(GS.IsPass, CASE WHEN M.GradePoints > 0 THEN 1 ELSE 0 END) AS IsPass,
               CASE WHEN X.Kind = 2 THEN X.Id WHEN W.Whole = 1 THEN NULL ELSE X.Id END AS SectionId
        FROM UNI_StudentGrade M WITH (NOLOCK)
        JOIN UNIStudents S WITH (NOLOCK) ON S.Id = M.StudentId
        LEFT JOIN UNI_StudentCourseSection R WITH (NOLOCK) ON R.StudentId = M.StudentId AND R.RegisterInId = M.RegisterInId AND R.CourseId = M.CourseId
        LEFT JOIN UNI_StudentSection SS WITH (NOLOCK) ON SS.StudentId = M.StudentId AND SS.DegreeId = M.DegreeId
        LEFT JOIN UNI_Section X WITH (NOLOCK) ON X.Id = CASE WHEN R.SectionId IS NOT NULL OR R.IsRetake = 1 THEN R.SectionId ELSE SS.SectionId END
        LEFT JOIN UNI_GradeScale GS WITH (NOLOCK) ON GS.Grade = M.Grade AND GS.Status = 1
        -- Whole: this part was taught or submitted as one class, so its grades are not split by main section.
        CROSS APPLY (SELECT CASE WHEN EXISTS (SELECT 1 FROM UNI_GradeSubmission Q WITH (NOLOCK)
                                              WHERE Q.DegreeId = M.DegreeId AND Q.RegisterInId = M.RegisterInId AND Q.SemesterNo = M.SemesterNo
                                                AND Q.CourseId = M.CourseId AND Q.Component = M.Component AND Q.SectionId IS NULL)
                                   OR EXISTS (SELECT 1 FROM UNI_TeacherCourse Q WITH (NOLOCK)
                                              WHERE Q.DegreeId = M.DegreeId AND Q.RegisterInId = M.RegisterInId AND Q.SemesterNo = M.SemesterNo
                                                AND Q.CourseId = M.CourseId AND Q.Component = M.Component AND Q.SectionId IS NULL)
                                 THEN 1 ELSE 0 END AS Whole) W
        WHERE M.DegreeId IN (SELECT Id FROM Deg)
          AND (ISNULL(@BranchId, 0) = 0 OR S.BranchId = @BranchId)
          AND (@SemesterId IS NULL OR M.RegisterInId = @SemesterId)
          AND (@AllDates = 1 OR M.RegisterInId IN (SELECT Id FROM Sem))
    ),
    Cls AS (
        SELECT DegreeId, RegisterInId, SemesterNo, CourseId, Component, SectionId,
               COUNT(DISTINCT StudentId) AS Students,
               SUM(CASE WHEN IsPublished = 1 THEN 1 ELSE 0 END) AS Published,
               SUM(CASE WHEN IsPublished = 1 AND IsPass = 1 THEN 1 ELSE 0 END) AS Passed,
               SUM(CASE WHEN IsPublished = 1 AND IsPass = 0 THEN 1 ELSE 0 END) AS Failed,
               MAX(PublishedTime) AS PublishedTime, MAX(ChangedTime) AS ChangedTime
        FROM Mark
        GROUP BY DegreeId, RegisterInId, SemesterNo, CourseId, Component, SectionId
    ),
    Sub AS (
        SELECT Q.DegreeId, Q.RegisterInId, Q.SemesterNo, Q.CourseId, Q.Component, Q.SectionId, Q.State, Q.SubmittedTime, Q.ReviewedTime, Q.TeacherId
        FROM UNI_GradeSubmission Q WITH (NOLOCK)
        JOIN UNI_Teacher T WITH (NOLOCK) ON T.Id = Q.TeacherId
        WHERE Q.DegreeId IN (SELECT Id FROM Deg)
          AND (ISNULL(@BranchId, 0) = 0 OR T.BranchId = @BranchId)
          AND (@SemesterId IS NULL OR Q.RegisterInId = @SemesterId)
          AND (@AllDates = 1 OR Q.RegisterInId IN (SELECT Id FROM Sem))
    ),
    Part AS (
        SELECT ISNULL(K.DegreeId, Q.DegreeId) AS DegreeId, ISNULL(K.RegisterInId, Q.RegisterInId) AS RegisterInId,
               ISNULL(K.SemesterNo, Q.SemesterNo) AS SemesterNo, ISNULL(K.CourseId, Q.CourseId) AS CourseId,
               ISNULL(K.Component, Q.Component) AS Component, ISNULL(K.SectionId, Q.SectionId) AS SectionId,
               ISNULL(K.Students, 0) AS Students, ISNULL(K.Published, 0) AS Published, ISNULL(K.Passed, 0) AS Passed, ISNULL(K.Failed, 0) AS Failed,
               Q.TeacherId, Q.SubmittedTime, K.PublishedTime,
               CASE WHEN Q.State = 1 AND NOT (ISNULL(K.PublishedTime, '19000101') >= Q.SubmittedTime AND K.PublishedTime >= K.ChangedTime) THEN 'Waiting'
                    WHEN Q.State = 2 AND ISNULL(K.PublishedTime, '19000101') < ISNULL(Q.ReviewedTime, Q.SubmittedTime) THEN 'Sent back'
                    WHEN K.Published > 0 THEN 'Published'
                    ELSE 'Draft' END AS State
        FROM Cls K
        FULL OUTER JOIN Sub Q ON Q.DegreeId = K.DegreeId AND Q.RegisterInId = K.RegisterInId AND Q.SemesterNo = K.SemesterNo
             AND Q.CourseId = K.CourseId AND Q.Component = K.Component
             AND (Q.SectionId = K.SectionId OR (Q.SectionId IS NULL AND K.SectionId IS NULL))
    )
    SELECT SEM.Id AS SemesterId, SEM.Code AS Semester, SEM.StartDate AS SemesterStart,
           G.Id AS DegreeId, G.DegreeCode, G.DegreeName AS Degree, G.Department, G.Faculty,
           P.SemesterNo, P.CourseId, C.Code AS CourseCode, C.Title AS Course, CASE P.Component WHEN 2 THEN 'Lab' ELSE 'Theory' END AS Part,
           X.[Name] AS Section, TE.[Name] AS Teacher, P.State, P.SubmittedTime, P.PublishedTime,
           P.Students, P.Published, P.Passed, P.Failed
    FROM Part P
    JOIN Deg G ON G.Id = P.DegreeId
    LEFT JOIN UNI_Course C WITH (NOLOCK) ON C.Id = P.CourseId
    LEFT JOIN UNIAcademicYearSemesterDetails SEM WITH (NOLOCK) ON SEM.Id = P.RegisterInId
    LEFT JOIN UNI_Section X WITH (NOLOCK) ON X.Id = P.SectionId
    LEFT JOIN UNI_TeacherCourse TC WITH (NOLOCK) ON TC.DegreeId = P.DegreeId AND TC.RegisterInId = P.RegisterInId AND TC.SemesterNo = P.SemesterNo
         AND TC.CourseId = P.CourseId AND TC.Component = P.Component
         AND (TC.SectionId = P.SectionId OR (TC.SectionId IS NULL AND P.SectionId IS NULL))
    LEFT JOIN UNI_Teacher TE WITH (NOLOCK) ON TE.Id = ISNULL(TC.TeacherId, P.TeacherId)
    ORDER BY SEM.StartDate, G.DegreeName, C.Code, X.[Name], P.Component
    OPTION (RECOMPILE);   -- plan for the filters actually chosen
END
GO
