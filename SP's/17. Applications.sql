-- 17. Dashboard_MyUni_Applications: online applications by degree, decision and test fee (Admissions tab, Online applications).
-- Decision: Under review, Confirmed or Rejected. TestFee: the state of the test fee challan, named as on the office's Applications page.
-- Check the USE line names the right database. Run the whole script (SSMS: F5; DBeaver: Execute script, Alt+X).

USE SAC400;
GO

DROP PROCEDURE IF EXISTS dbo.Dashboard_MyUni_Applications;
GO
CREATE PROCEDURE dbo.Dashboard_MyUni_Applications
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

    -- An application belongs to no semester, so @SemesterId is accepted but not used; the dates go by the day it was made.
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
    )
    SELECT G.Id AS DegreeId, G.DegreeCode, G.DegreeName AS Degree, G.Department, G.Faculty,
           CASE A.AdmissionStatus WHEN 1 THEN 'Confirmed' WHEN 2 THEN 'Rejected' ELSE 'Under review' END AS Decision,
           F.TestFee, COUNT(*) AS Applications, SUM(CASE WHEN F.TestFee = 'Unpaid' THEN ISNULL(CH.TotalAmount, 0) ELSE 0 END) AS UnpaidAmount
    FROM UNI_StudentsApplication A WITH (NOLOCK)
    LEFT JOIN Deg G ON G.Id = A.DegreeId
    LEFT JOIN UNIStudents S WITH (NOLOCK) ON S.Id = A.StudentId
    LEFT JOIN UNIDegree UD0 WITH (NOLOCK) ON UD0.Id = A.DegreeId
    LEFT JOIN UNIStudentsChallan CH WITH (NOLOCK) ON CH.Id = A.StudentChallanId
    CROSS APPLY (SELECT CASE WHEN CH.Id IS NULL THEN 'No challan'
                             WHEN CH.ChallanStatus IN (62, 1) THEN 'Paid'
                             WHEN CH.ChallanStatus = 63 THEN 'Expired'
                             WHEN CH.ChallanStatus = 64 THEN 'Adjusted'
                             WHEN CH.ChallanStatus IN (40, 65, 66) THEN 'Cancelled'
                             ELSE 'Unpaid' END AS TestFee) F
    WHERE A.Status = 1
      AND (G.Id IS NOT NULL OR (A.DegreeId IS NULL AND @DegreeId IS NULL AND ISNULL(@DepartmentId, 0) = 0 AND @FacultyId IS NULL))
      AND (ISNULL(@BranchId, 0) = 0 OR ISNULL(S.BranchId, UD0.BranchId) = @BranchId)
      AND A.CreatedOn >= @From AND A.CreatedOn < @To
    GROUP BY G.Id, G.DegreeCode, G.DegreeName, G.Department, G.Faculty, A.AdmissionStatus, F.TestFee
    ORDER BY G.DegreeName
    OPTION (RECOMPILE);   -- plan for the filters actually chosen
END
GO
