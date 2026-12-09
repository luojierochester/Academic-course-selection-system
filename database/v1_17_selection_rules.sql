
USE edu_exp3_lab;
SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

DROP PROCEDURE IF EXISTS sp_enroll_student_strict;
DROP PROCEDURE IF EXISTS sp_drop_student_strict;

DELIMITER $$

CREATE PROCEDURE sp_enroll_student_strict(
  IN p_Sno VARCHAR(20),
  IN p_offering_id BIGINT UNSIGNED,
  IN p_operator_name VARCHAR(80)
)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
  DECLARE v_term_code VARCHAR(20);
  DECLARE v_course_no VARCHAR(20);
  DECLARE v_student_status VARCHAR(12) DEFAULT '';
  DECLARE v_offering_status VARCHAR(12) DEFAULT '';
  DECLARE v_term_status VARCHAR(12) DEFAULT '';
  DECLARE v_selection_start DATETIME;
  DECLARE v_selection_end DATETIME;
  DECLARE v_capacity INT UNSIGNED DEFAULT 0;
  DECLARE v_enrolled_count INT DEFAULT 0;
  DECLARE v_current_status VARCHAR(12) DEFAULT '';
  DECLARE v_enrollment_exists INT DEFAULT 0;
  DECLARE v_offering_exists INT DEFAULT 0;
  DECLARE v_duplicate_course INT DEFAULT 0;
  DECLARE v_schedule_conflict INT DEFAULT 0;
  DECLARE v_now DATETIME(3);

  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    SET @edu_exp3_operator_name = NULL;
    RESIGNAL;
  END;

  SET @edu_exp3_operator_name = COALESCE(p_operator_name, 'APPLICATION');
  SET v_now = CURRENT_TIMESTAMP(3);
  START TRANSACTION;

  SELECT COALESCE(MAX(student_status), '') INTO v_student_status
  FROM Student WHERE Sno = p_Sno;
  IF v_student_status <> '在读' THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'student is not active';
  END IF;

  SELECT COUNT(*) INTO v_offering_exists
  FROM CourseOffering WHERE offering_id = p_offering_id;
  IF v_offering_exists = 0 THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'offering does not exist';
  END IF;

  SELECT co.term_code, co.Cno, co.offering_status, co.capacity,
         t.term_status, t.selection_start, t.selection_end
    INTO v_term_code, v_course_no, v_offering_status, v_capacity,
         v_term_status, v_selection_start, v_selection_end
  FROM CourseOffering co
  JOIN Term t ON t.term_code = co.term_code
  WHERE co.offering_id = p_offering_id
  FOR UPDATE;

  INSERT INTO StudentTermGuard (Sno, term_code) VALUES (p_Sno, v_term_code)
  ON DUPLICATE KEY UPDATE version_no = version_no;
  SELECT version_no INTO @edu_exp3_guard_version
  FROM StudentTermGuard WHERE Sno = p_Sno AND term_code = v_term_code FOR UPDATE;

  IF v_offering_status <> '开放' THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'offering is not open';
  END IF;
  IF v_term_status <> '选课中' OR v_now < v_selection_start OR v_now > v_selection_end THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'selection window is closed';
  END IF;

  SELECT COUNT(*) INTO v_enrollment_exists
  FROM SC WHERE Sno = p_Sno AND offering_id = p_offering_id;
  IF v_enrollment_exists > 0 THEN
    SELECT enrollment_status INTO v_current_status
    FROM SC WHERE Sno = p_Sno AND offering_id = p_offering_id FOR UPDATE;
  END IF;
  IF v_current_status IN ('在读', '完成') THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'student already has this enrollment';
  END IF;

  SELECT COUNT(*) INTO v_duplicate_course
  FROM SC sc
  JOIN CourseOffering other_offering ON other_offering.offering_id = sc.offering_id
  WHERE sc.Sno = p_Sno
    AND other_offering.term_code = v_term_code
    AND other_offering.Cno = v_course_no
    AND other_offering.offering_id <> p_offering_id
    AND sc.enrollment_status IN ('在读', '完成');
  IF v_duplicate_course > 0 THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'student already selected this course in the term';
  END IF;

  SELECT COUNT(*) INTO v_schedule_conflict
  FROM OfferingSchedule new_schedule
  JOIN SC existing_sc
    ON existing_sc.Sno = p_Sno
   AND existing_sc.enrollment_status IN ('在读', '完成')
  JOIN OfferingSchedule existing_schedule
    ON existing_schedule.offering_id = existing_sc.offering_id
  WHERE new_schedule.offering_id = p_offering_id
    AND new_schedule.weekday = existing_schedule.weekday
    AND new_schedule.start_period <= existing_schedule.end_period
    AND existing_schedule.start_period <= new_schedule.end_period;
  IF v_schedule_conflict > 0 THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'schedule conflicts with existing enrollment';
  END IF;

  SELECT COUNT(*) INTO v_enrolled_count
  FROM SC WHERE offering_id = p_offering_id AND enrollment_status IN ('在读', '完成');
  IF v_enrolled_count >= v_capacity THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'offering is full';
  END IF;

  IF v_current_status = '退选' THEN
    UPDATE SC
    SET enrollment_status = '在读', dropped_at = NULL, enrolled_at = CURRENT_TIMESTAMP(3)
    WHERE Sno = p_Sno AND offering_id = p_offering_id;
  ELSE
    INSERT INTO SC (Sno, offering_id, enrollment_status)
    VALUES (p_Sno, p_offering_id, '在读');
  END IF;

  COMMIT;
  SET @edu_exp3_operator_name = NULL;
  SELECT 'PASS' AS result, p_Sno AS Sno, p_offering_id AS offering_id, v_term_code AS term_code;
END$$

CREATE PROCEDURE sp_drop_student_strict(
  IN p_Sno VARCHAR(20),
  IN p_offering_id BIGINT UNSIGNED,
  IN p_operator_name VARCHAR(80)
)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
  DECLARE v_term_code VARCHAR(20);
  DECLARE v_student_status VARCHAR(12) DEFAULT '';
  DECLARE v_term_status VARCHAR(12) DEFAULT '';
  DECLARE v_selection_start DATETIME;
  DECLARE v_selection_end DATETIME;
  DECLARE v_current_status VARCHAR(12) DEFAULT '';
  DECLARE v_enrollment_exists INT DEFAULT 0;
  DECLARE v_offering_exists INT DEFAULT 0;
  DECLARE v_now DATETIME(3);

  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    SET @edu_exp3_operator_name = NULL;
    RESIGNAL;
  END;

  SET @edu_exp3_operator_name = COALESCE(p_operator_name, 'APPLICATION');
  SET v_now = CURRENT_TIMESTAMP(3);
  START TRANSACTION;

  SELECT COALESCE(MAX(student_status), '') INTO v_student_status
  FROM Student WHERE Sno = p_Sno;
  IF v_student_status <> '在读' THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'student is not active';
  END IF;

  SELECT COUNT(*) INTO v_offering_exists
  FROM CourseOffering WHERE offering_id = p_offering_id;
  IF v_offering_exists = 0 THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'offering does not exist';
  END IF;

  SELECT co.term_code, t.term_status, t.selection_start, t.selection_end
    INTO v_term_code, v_term_status, v_selection_start, v_selection_end
  FROM CourseOffering co
  JOIN Term t ON t.term_code = co.term_code
  WHERE co.offering_id = p_offering_id
  FOR UPDATE;

  INSERT INTO StudentTermGuard (Sno, term_code) VALUES (p_Sno, v_term_code)
  ON DUPLICATE KEY UPDATE version_no = version_no;
  SELECT version_no INTO @edu_exp3_guard_version
  FROM StudentTermGuard WHERE Sno = p_Sno AND term_code = v_term_code FOR UPDATE;

  IF v_term_status <> '选课中' OR v_now < v_selection_start OR v_now > v_selection_end THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'selection window is closed';
  END IF;

  SELECT COUNT(*) INTO v_enrollment_exists
  FROM SC WHERE Sno = p_Sno AND offering_id = p_offering_id;
  IF v_enrollment_exists = 0 THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'enrollment is not active';
  END IF;
  SELECT enrollment_status INTO v_current_status
  FROM SC WHERE Sno = p_Sno AND offering_id = p_offering_id FOR UPDATE;
  IF v_current_status <> '在读' THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'enrollment is not active';
  END IF;

  UPDATE SC
  SET enrollment_status = '退选', dropped_at = CURRENT_TIMESTAMP(3)
  WHERE Sno = p_Sno AND offering_id = p_offering_id;

  COMMIT;
  SET @edu_exp3_operator_name = NULL;
  SELECT 'PASS' AS result, p_Sno AS Sno, p_offering_id AS offering_id, v_term_code AS term_code;
END$$

DELIMITER ;

GRANT EXECUTE ON PROCEDURE edu_exp3_lab.sp_enroll_student_strict TO 'edu_exp3_app'@'%';
GRANT EXECUTE ON PROCEDURE edu_exp3_lab.sp_drop_student_strict TO 'edu_exp3_app'@'%';

-- checksum_sha256 是将本文件 checksum_sha256 值替换为 CANONICAL_SOURCE_HASH 后计算的源文件 SHA-256。
INSERT INTO SchemaVersion (version_no, description, script_name, checksum_sha256, applied_by)
VALUES ('1.2.0', '严格选课规则：选课窗口、同课重复和时间冲突', 'v1_17_selection_rules.sql', '74A1C5AE7B92B8CE51291BE0CD2AC5FA4E7BE771141188B535773C5684B87BB7', CURRENT_USER())
ON DUPLICATE KEY UPDATE description = VALUES(description), script_name = VALUES(script_name), checksum_sha256 = VALUES(checksum_sha256);

SELECT 'strict_selection_objects' AS check_name,
       (SELECT COUNT(*) FROM information_schema.routines
        WHERE routine_schema = 'edu_exp3_lab'
          AND routine_name IN ('sp_enroll_student_strict', 'sp_drop_student_strict')) AS procedures;
