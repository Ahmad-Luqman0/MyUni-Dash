-- CLEAR DEMO SETUP: deletes every row of the degree, degree fee, academic calendar, semester, admission announcement and
-- bank receipt tables, so the demo can be set up again from an empty start.
--
-- DRY RUN BY DEFAULT: with @Commit = 0 it deletes inside a transaction, prints the counts, then rolls back (nothing changes).
-- To really delete, set @Commit = 1 below and run it again.
--
-- It deletes ALL rows of these tables, for every company (in SAC400 today they hold company 1's rows only).
-- No foreign key or trigger guards these tables, so other tables are NOT cleared and keep pointing at the deleted rows by id:
-- UNIStudents, UNIStudentsChallan, UNIStudentsRegistrations, UNIStudentsLedger, UNI_Curriculum, UNI_StudentsApplication,
-- UNI_StudentGrade, UNIFeeDiscountDetails (DegreeId). Clear or re-point those too if the demo should start fully clean.
--
-- Check the USE line names the right database. Run the whole script (SSMS: F5; DBeaver: Execute script, Alt+X).

USE SAC400;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;   -- any error rolls back everything

DECLARE @Commit BIT = 0;   -- 0 = dry run (roll back), 1 = delete for real

DECLARE @Result TABLE (Seq INT, TableName SYSNAME, RowsBefore INT, RowsDeleted INT);

BEGIN TRANSACTION;

    -- Detail tables before their headers.
    INSERT INTO @Result SELECT 1,  'UNIBankReceiptsDetail',           (SELECT COUNT(*) FROM dbo.UNIBankReceiptsDetail), NULL;
    DELETE FROM dbo.UNIBankReceiptsDetail;           UPDATE @Result SET RowsDeleted = @@ROWCOUNT WHERE Seq = 1;

    INSERT INTO @Result SELECT 2,  'UNIBankReceipts',                 (SELECT COUNT(*) FROM dbo.UNIBankReceipts), NULL;
    DELETE FROM dbo.UNIBankReceipts;                 UPDATE @Result SET RowsDeleted = @@ROWCOUNT WHERE Seq = 2;

    INSERT INTO @Result SELECT 3,  'UNIAdmissionAnnouncementDetails', (SELECT COUNT(*) FROM dbo.UNIAdmissionAnnouncementDetails), NULL;
    DELETE FROM dbo.UNIAdmissionAnnouncementDetails; UPDATE @Result SET RowsDeleted = @@ROWCOUNT WHERE Seq = 3;

    INSERT INTO @Result SELECT 4,  'UNIAdmissionAnnouncement',        (SELECT COUNT(*) FROM dbo.UNIAdmissionAnnouncement), NULL;
    DELETE FROM dbo.UNIAdmissionAnnouncement;        UPDATE @Result SET RowsDeleted = @@ROWCOUNT WHERE Seq = 4;

    INSERT INTO @Result SELECT 5,  'UNIDegreeFeeDetails',             (SELECT COUNT(*) FROM dbo.UNIDegreeFeeDetails), NULL;
    DELETE FROM dbo.UNIDegreeFeeDetails;             UPDATE @Result SET RowsDeleted = @@ROWCOUNT WHERE Seq = 5;

    INSERT INTO @Result SELECT 6,  'UNIDegreeFee',                    (SELECT COUNT(*) FROM dbo.UNIDegreeFee), NULL;
    DELETE FROM dbo.UNIDegreeFee;                    UPDATE @Result SET RowsDeleted = @@ROWCOUNT WHERE Seq = 6;

    INSERT INTO @Result SELECT 7,  'UNIAcademicCalenderEvents',       (SELECT COUNT(*) FROM dbo.UNIAcademicCalenderEvents), NULL;
    DELETE FROM dbo.UNIAcademicCalenderEvents;       UPDATE @Result SET RowsDeleted = @@ROWCOUNT WHERE Seq = 7;

    INSERT INTO @Result SELECT 8,  'UNIAcademicYearSemesterDetails',  (SELECT COUNT(*) FROM dbo.UNIAcademicYearSemesterDetails), NULL;
    DELETE FROM dbo.UNIAcademicYearSemesterDetails;  UPDATE @Result SET RowsDeleted = @@ROWCOUNT WHERE Seq = 8;

    INSERT INTO @Result SELECT 9,  'UNIAcademicYearSemester',         (SELECT COUNT(*) FROM dbo.UNIAcademicYearSemester), NULL;
    DELETE FROM dbo.UNIAcademicYearSemester;         UPDATE @Result SET RowsDeleted = @@ROWCOUNT WHERE Seq = 9;

    INSERT INTO @Result SELECT 10, 'UNIAcademicCalender',             (SELECT COUNT(*) FROM dbo.UNIAcademicCalender), NULL;
    DELETE FROM dbo.UNIAcademicCalender;             UPDATE @Result SET RowsDeleted = @@ROWCOUNT WHERE Seq = 10;

    INSERT INTO @Result SELECT 11, 'UNIDegree',                       (SELECT COUNT(*) FROM dbo.UNIDegree), NULL;
    DELETE FROM dbo.UNIDegree;                       UPDATE @Result SET RowsDeleted = @@ROWCOUNT WHERE Seq = 11;

IF @Commit = 1
BEGIN
    COMMIT TRANSACTION;
    SELECT 'DELETED (committed)' AS Outcome, TableName, RowsBefore, RowsDeleted FROM @Result ORDER BY Seq;
END
ELSE
BEGIN
    ROLLBACK TRANSACTION;   -- table variables keep their rows after a rollback, so the counts can still be shown
    SELECT 'DRY RUN (rolled back, nothing changed)' AS Outcome, TableName, RowsBefore, RowsDeleted FROM @Result ORDER BY Seq;
END
