-- 实验三严格成绩发布权限过程
-- 先执行 v1_01_schema_and_seed.sql、v1_07_enterprise_foundation.sql、v1_17_selection_rules.sql。

USE edu_exp3_lab;
SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

DROP PROCEDURE IF EXISTS sp_publish_grade_strict;

DELIMITER $$

CREATE PROCEDURE sp_publish_grade_strict(
  IN p_Sno VARCHAR(20),
  IN p_offering_id BIGINT UNSIGNED,
  IN p_teacher_no VARCHAR(20),
  IN p_score DECIMAL(5,2),
  IN p_operator_name VARCHAR(80)
)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
  DECLARE v_status VARCHAR(12) DEFAULT '';
  DECLARE v_teacher_status VARCHAR(12) DEFAULT '';
  DECLARE v_offering_exists INT DEFAULT 0;
  DECLARE v_locked_offering BIGINT UNSIGNED DEFAULT NULL;
  DECLARE v_teacher_exists INT DEFAULT 0;
  DECLARE v_teacher_assigned INT DEFAULT 0;
  DECLARE v_locked_teacher_no VARCHAR(20) DEFAULT NULL;
  DECLARE v_enrollment_exists INT DEFAULT 0;

  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    SET @edu_exp3_operator_name = NULL;
    RESIGNAL;
  END;

  IF p_score IS NULL OR p_score < 0 OR p_score > 100 THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'score must be between 0 and 100';
  END IF;
  IF p_teacher_no IS NULL OR CHAR_LENGTH(TRIM(p_teacher_no)) = 0 THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'teacher binding is required';
  END IF;

  SET @edu_exp3_operator_name = COALESCE(p_operator_name, 'APPLICATION');
  START TRANSACTION;

  SELECT COUNT(*) INTO v_offering_exists
  FROM CourseOffering WHERE offering_id = p_offering_id;
  IF v_offering_exists = 0 THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'offering does not exist';
  END IF;

  SELECT offering_id INTO v_locked_offering
  FROM CourseOffering
  WHERE offering_id = p_offering_id
  FOR UPDATE;

  SELECT COUNT(*) INTO v_teacher_exists
  FROM Teacher WHERE teacher_no = p_teacher_no;
  IF v_teacher_exists = 0 THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'teacher does not exist';
  END IF;

  SELECT teacher_status INTO v_teacher_status
  FROM Teacher
  WHERE teacher_no = p_teacher_no
  FOR UPDATE;
  IF v_teacher_status <> '在职' THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'teacher is not active';
  END IF;

  SELECT COUNT(*) INTO v_teacher_assigned
  FROM OfferingTeacher
  WHERE offering_id = p_offering_id AND teacher_no = p_teacher_no;
  IF v_teacher_assigned = 0 THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'teacher is not assigned to this offering';
  END IF;

  SELECT teacher_no INTO v_locked_teacher_no
  FROM OfferingTeacher
  WHERE offering_id = p_offering_id AND teacher_no = p_teacher_no
  LIMIT 1
  FOR UPDATE;

  SELECT COUNT(*) INTO v_enrollment_exists
  FROM SC WHERE Sno = p_Sno AND offering_id = p_offering_id;
  IF v_enrollment_exists = 0 THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'enrollment is not gradable';
  END IF;

  SELECT enrollment_status INTO v_status
  FROM SC WHERE Sno = p_Sno AND offering_id = p_offering_id FOR UPDATE;
  IF v_status NOT IN ('在读', '完成') THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'enrollment is not gradable';
  END IF;

  UPDATE SC
  SET score = p_score,
      grade_status = CASE WHEN grade_status IN ('已发布', '更正') THEN '更正' ELSE '已发布' END,
      published_at = CURRENT_TIMESTAMP(3),
      grade_version = grade_version + 1
  WHERE Sno = p_Sno AND offering_id = p_offering_id;

  COMMIT;
  SET @edu_exp3_operator_name = NULL;
  SELECT 'PASS' AS result, p_Sno AS Sno, p_offering_id AS offering_id,
         p_teacher_no AS teacher_no, p_score AS score;
END$$

DELIMITER ;

GRANT EXECUTE ON PROCEDURE edu_exp3_lab.sp_publish_grade_strict TO 'edu_exp3_app'@'%';

INSERT INTO SchemaVersion (version_no, description, script_name, checksum_sha256, applied_by)
VALUES ('1.3.0', '严格成绩发布权限：教师在职、教学班归属与成绩状态校验', 'v1_18_grade_rules.sql', 'BD1027009380B2F9BCBA05E7477C2448AF4DEB5311FC947530D238FBA0F9C0E8', CURRENT_USER())
ON DUPLICATE KEY UPDATE description = VALUES(description), script_name = VALUES(script_name), checksum_sha256 = VALUES(checksum_sha256);

SELECT 'strict_grade_objects' AS check_name,
       (SELECT COUNT(*) FROM information_schema.routines
        WHERE routine_schema = 'edu_exp3_lab'
          AND routine_name = 'sp_publish_grade_strict') AS procedures;
