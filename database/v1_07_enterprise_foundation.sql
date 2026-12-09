USE edu_exp3_lab;
SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS SchemaVersion (
  version_no VARCHAR(30) NOT NULL,
  description VARCHAR(255) NOT NULL,
  script_name VARCHAR(120) NOT NULL,
  checksum_sha256 CHAR(64) NOT NULL,
  applied_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  applied_by VARCHAR(80) NOT NULL DEFAULT 'migration',
  PRIMARY KEY (version_no)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='数据库迁移版本记录';

SET @schema_version_script_column = IF(
  (SELECT COUNT(*) FROM information_schema.columns WHERE table_schema = DATABASE() AND LOWER(table_name) = 'schemaversion' AND LOWER(column_name) = 'script_name') = 0,
  'ALTER TABLE SchemaVersion ADD COLUMN script_name VARCHAR(120) NOT NULL DEFAULT ''unknown'' AFTER description',
  'SELECT 1'
);
PREPARE stmt_schema_version_script FROM @schema_version_script_column;
EXECUTE stmt_schema_version_script;
DEALLOCATE PREPARE stmt_schema_version_script;

SET @schema_version_checksum_column = IF(
  (SELECT COUNT(*) FROM information_schema.columns WHERE table_schema = DATABASE() AND LOWER(table_name) = 'schemaversion' AND LOWER(column_name) = 'checksum_sha256') = 0,
  'ALTER TABLE SchemaVersion ADD COLUMN checksum_sha256 CHAR(64) NOT NULL DEFAULT '''' AFTER script_name',
  'SELECT 1'
);
PREPARE stmt_schema_version_checksum FROM @schema_version_checksum_column;
EXECUTE stmt_schema_version_checksum;
DEALLOCATE PREPARE stmt_schema_version_checksum;

CREATE TABLE IF NOT EXISTS AuditChainState (
  state_id TINYINT UNSIGNED NOT NULL,
  last_hash BINARY(32) NULL,
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (state_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='审计哈希链状态';

INSERT INTO AuditChainState (state_id) VALUES (1)
ON DUPLICATE KEY UPDATE state_id = state_id;

INSERT INTO SchemaVersion (version_no, description, script_name, checksum_sha256, applied_by)
VALUES ('1.1.0', '企业级基础增强：关键事务过程、审计触发器和最小权限角色', 'v1_01_schema_and_seed.sql', 'B4E498A509E310537A898868B609BD429E0A3A72FECCF478FDA026E78FF5BBFB', CURRENT_USER())
ON DUPLICATE KEY UPDATE description = VALUES(description), script_name = VALUES(script_name), checksum_sha256 = VALUES(checksum_sha256);

CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_student_directory_masked AS
SELECT
  Sno,
  Sname,
  Ssex,
  student_status,
  dept_id,
  CASE
    WHEN email IS NULL THEN NULL
    WHEN INSTR(email, '@') <= 2 THEN CONCAT('***', SUBSTRING(email, INSTR(email, '@')))
    ELSE CONCAT(LEFT(email, 2), '***', SUBSTRING(email, INSTR(email, '@')))
  END AS email_masked,
  YEAR(birth_date) AS birth_year
FROM Student;

DROP TRIGGER IF EXISTS trg_auditlog_before_insert;
DROP TRIGGER IF EXISTS trg_auditlog_no_update;
DROP TRIGGER IF EXISTS trg_auditlog_no_delete;
DROP TRIGGER IF EXISTS trg_sc_after_insert;
DROP TRIGGER IF EXISTS trg_sc_after_update;
DROP PROCEDURE IF EXISTS sp_enroll_student;
DROP PROCEDURE IF EXISTS sp_drop_student;
DROP PROCEDURE IF EXISTS sp_publish_grade;

DELIMITER $$

CREATE TRIGGER trg_auditlog_before_insert
BEFORE INSERT ON AuditLog
FOR EACH ROW
BEGIN
  DECLARE v_prev_hash BINARY(32);
  SELECT last_hash INTO v_prev_hash
  FROM AuditChainState WHERE state_id = 1 FOR UPDATE;
  SET NEW.request_id = COALESCE(NEW.request_id, @edu_exp3_request_id);
  SET NEW.source_ip = IF(@edu_exp3_source_ip IS NULL, NULL, INET6_ATON(@edu_exp3_source_ip));
  SET NEW.prev_hash = v_prev_hash;
  SET NEW.entry_hash = UNHEX(SHA2(CONCAT(
    COALESCE(NEW.request_id, ''),
    COALESCE(NEW.action_name, ''),
    COALESCE(NEW.entity_name, ''),
    COALESCE(NEW.record_key, ''),
    COALESCE(CAST(NEW.before_data AS CHAR), ''),
    COALESCE(CAST(NEW.after_data AS CHAR), ''),
    COALESCE(HEX(v_prev_hash), '')
  ), 256));
  UPDATE AuditChainState SET last_hash = NEW.entry_hash WHERE state_id = 1;
END$$

CREATE TRIGGER trg_auditlog_no_update
BEFORE UPDATE ON AuditLog
FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'AuditLog is append-only';
END$$

CREATE TRIGGER trg_auditlog_no_delete
BEFORE DELETE ON AuditLog
FOR EACH ROW
BEGIN
  SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'AuditLog is append-only';
END$$

CREATE TRIGGER trg_sc_after_insert
AFTER INSERT ON SC
FOR EACH ROW
BEGIN
  INSERT INTO EnrollmentEvent (Sno, offering_id, event_type, operator_name, reason)
  VALUES (NEW.Sno, NEW.offering_id, '选课', COALESCE(@edu_exp3_operator_name, 'SYSTEM_TRIGGER'), 'SC 新增自动记录');
  INSERT INTO AuditLog (actor_user_id, request_id, action_name, entity_name, record_key, before_data, after_data)
  VALUES (
    @edu_exp3_actor_user_id, @edu_exp3_request_id, 'ENROLL', 'SC', CONCAT(NEW.Sno, '/', NEW.offering_id), NULL,
    JSON_OBJECT('Sno', NEW.Sno, 'offering_id', NEW.offering_id, 'enrollment_status', NEW.enrollment_status)
  );
END$$

CREATE TRIGGER trg_sc_after_update
AFTER UPDATE ON SC
FOR EACH ROW
BEGIN
  IF OLD.enrollment_status <> NEW.enrollment_status AND NEW.enrollment_status = '退选' THEN
    INSERT INTO EnrollmentEvent (Sno, offering_id, event_type, operator_name, reason)
    VALUES (NEW.Sno, NEW.offering_id, '退选', COALESCE(@edu_exp3_operator_name, 'SYSTEM_TRIGGER'), 'SC 状态变更自动记录');
  END IF;
  IF OLD.enrollment_status <> NEW.enrollment_status AND NEW.enrollment_status = '完成' THEN
    INSERT INTO EnrollmentEvent (Sno, offering_id, event_type, operator_name, reason)
    VALUES (NEW.Sno, NEW.offering_id, '完成', COALESCE(@edu_exp3_operator_name, 'SYSTEM_TRIGGER'), 'SC 状态变更自动记录');
  END IF;
  IF OLD.grade_status <> NEW.grade_status AND NEW.grade_status = '已发布' THEN
    INSERT INTO EnrollmentEvent (Sno, offering_id, event_type, operator_name, reason)
    VALUES (NEW.Sno, NEW.offering_id, '成绩发布', COALESCE(@edu_exp3_operator_name, 'SYSTEM_TRIGGER'), '成绩发布自动记录');
  END IF;
  IF OLD.grade_status <> NEW.grade_status AND NEW.grade_status = '更正' THEN
    INSERT INTO EnrollmentEvent (Sno, offering_id, event_type, operator_name, reason)
    VALUES (NEW.Sno, NEW.offering_id, '成绩更正', COALESCE(@edu_exp3_operator_name, 'SYSTEM_TRIGGER'), '成绩更正自动记录');
  END IF;
  INSERT INTO AuditLog (actor_user_id, request_id, action_name, entity_name, record_key, before_data, after_data)
  VALUES (
    @edu_exp3_actor_user_id, @edu_exp3_request_id, 'UPDATE_SC', 'SC', CONCAT(NEW.Sno, '/', NEW.offering_id),
    JSON_OBJECT('enrollment_status', OLD.enrollment_status, 'score', OLD.score, 'grade_status', OLD.grade_status, 'published_at', OLD.published_at),
    JSON_OBJECT('enrollment_status', NEW.enrollment_status, 'score', NEW.score, 'grade_status', NEW.grade_status, 'published_at', NEW.published_at)
  );
END$$

DELIMITER ;

DELIMITER $$

CREATE PROCEDURE sp_enroll_student(
  IN p_Sno VARCHAR(20),
  IN p_offering_id BIGINT UNSIGNED,
  IN p_operator_name VARCHAR(80)
)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
  DECLARE v_term_code VARCHAR(20);
  DECLARE v_student_status VARCHAR(12);
  DECLARE v_offering_status VARCHAR(12);
  DECLARE v_capacity INT UNSIGNED;
  DECLARE v_enrolled_count INT DEFAULT 0;
  DECLARE v_current_status VARCHAR(12) DEFAULT '';
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    SET @edu_exp3_operator_name = NULL;
    RESIGNAL;
  END;
  SET @edu_exp3_operator_name = COALESCE(p_operator_name, 'APPLICATION');
  START TRANSACTION;
  SELECT COALESCE(MAX(student_status), '') INTO v_student_status FROM Student WHERE Sno = p_Sno;
  IF v_student_status <> '在读' THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'student is not active';
  END IF;
  SELECT COALESCE(MAX(term_code), '') INTO v_term_code FROM CourseOffering WHERE offering_id = p_offering_id;
  IF v_term_code = '' THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'offering does not exist';
  END IF;
  INSERT INTO StudentTermGuard (Sno, term_code) VALUES (p_Sno, v_term_code)
  ON DUPLICATE KEY UPDATE version_no = version_no;
  SELECT version_no INTO @edu_exp3_guard_version FROM StudentTermGuard
  WHERE Sno = p_Sno AND term_code = v_term_code FOR UPDATE;
  SELECT offering_status, capacity INTO v_offering_status, v_capacity
  FROM CourseOffering WHERE offering_id = p_offering_id FOR UPDATE;
  IF v_offering_status <> '开放' THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'offering is not open';
  END IF;
  SELECT COALESCE(MAX(enrollment_status), '') INTO v_current_status
  FROM SC WHERE Sno = p_Sno AND offering_id = p_offering_id FOR UPDATE;
  IF v_current_status IN ('在读', '完成') THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'student already has this enrollment';
  END IF;
  SELECT COUNT(*) INTO v_enrolled_count FROM SC
  WHERE offering_id = p_offering_id AND enrollment_status IN ('在读', '完成') FOR UPDATE;
  IF v_enrolled_count >= v_capacity THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'offering is full';
  END IF;
  IF v_current_status = '退选' THEN
    UPDATE SC SET enrollment_status = '在读', dropped_at = NULL, enrolled_at = CURRENT_TIMESTAMP(3)
    WHERE Sno = p_Sno AND offering_id = p_offering_id;
  ELSE
    INSERT INTO SC (Sno, offering_id, enrollment_status) VALUES (p_Sno, p_offering_id, '在读');
  END IF;
  COMMIT;
  SET @edu_exp3_operator_name = NULL;
  SELECT 'PASS' AS result, p_Sno AS Sno, p_offering_id AS offering_id;
END$$

CREATE PROCEDURE sp_drop_student(
  IN p_Sno VARCHAR(20),
  IN p_offering_id BIGINT UNSIGNED,
  IN p_operator_name VARCHAR(80)
)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
  DECLARE v_term_code VARCHAR(20);
  DECLARE v_current_status VARCHAR(12) DEFAULT '';
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    SET @edu_exp3_operator_name = NULL;
    RESIGNAL;
  END;
  SET @edu_exp3_operator_name = COALESCE(p_operator_name, 'APPLICATION');
  START TRANSACTION;
  SELECT COALESCE(MAX(term_code), '') INTO v_term_code FROM CourseOffering WHERE offering_id = p_offering_id;
  IF v_term_code = '' THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'offering does not exist';
  END IF;
  INSERT INTO StudentTermGuard (Sno, term_code) VALUES (p_Sno, v_term_code)
  ON DUPLICATE KEY UPDATE version_no = version_no;
  SELECT version_no INTO @edu_exp3_guard_version FROM StudentTermGuard
  WHERE Sno = p_Sno AND term_code = v_term_code FOR UPDATE;
  SELECT offering_id INTO @edu_exp3_offering_lock FROM CourseOffering
  WHERE offering_id = p_offering_id FOR UPDATE;
  SELECT COALESCE(MAX(enrollment_status), '') INTO v_current_status
  FROM SC WHERE Sno = p_Sno AND offering_id = p_offering_id FOR UPDATE;
  IF v_current_status <> '在读' THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'enrollment is not active';
  END IF;
  UPDATE SC SET enrollment_status = '退选', dropped_at = CURRENT_TIMESTAMP(3)
  WHERE Sno = p_Sno AND offering_id = p_offering_id;
  COMMIT;
  SET @edu_exp3_operator_name = NULL;
  SELECT 'PASS' AS result, p_Sno AS Sno, p_offering_id AS offering_id;
END$$

CREATE PROCEDURE sp_publish_grade(
  IN p_Sno VARCHAR(20),
  IN p_offering_id BIGINT UNSIGNED,
  IN p_score DECIMAL(5,2),
  IN p_operator_name VARCHAR(80)
)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
  DECLARE v_status VARCHAR(12) DEFAULT '';
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    SET @edu_exp3_operator_name = NULL;
    RESIGNAL;
  END;
  IF p_score IS NULL OR p_score < 0 OR p_score > 100 THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'score must be between 0 and 100';
  END IF;
  SET @edu_exp3_operator_name = COALESCE(p_operator_name, 'APPLICATION');
  START TRANSACTION;
  SELECT COALESCE(MAX(enrollment_status), '') INTO v_status
  FROM SC WHERE Sno = p_Sno AND offering_id = p_offering_id FOR UPDATE;
  IF v_status = '' OR v_status = '退选' THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 1644, MESSAGE_TEXT = 'enrollment is not gradable';
  END IF;
  UPDATE SC SET score = p_score, grade_status = '已发布', published_at = CURRENT_TIMESTAMP(3), grade_version = grade_version + 1
  WHERE Sno = p_Sno AND offering_id = p_offering_id;
  COMMIT;
  SET @edu_exp3_operator_name = NULL;
  SELECT 'PASS' AS result, p_Sno AS Sno, p_offering_id AS offering_id, p_score AS score;
END$$

DELIMITER ;

CREATE ROLE IF NOT EXISTS 'edu_exp3_readonly'@'%';
CREATE ROLE IF NOT EXISTS 'edu_exp3_student'@'%';
CREATE ROLE IF NOT EXISTS 'edu_exp3_teacher'@'%';
CREATE ROLE IF NOT EXISTS 'edu_exp3_academic'@'%';
CREATE ROLE IF NOT EXISTS 'edu_exp3_auditor'@'%';

GRANT SELECT ON edu_exp3_lab.Department TO 'edu_exp3_readonly'@'%';
GRANT SELECT ON edu_exp3_lab.Course TO 'edu_exp3_readonly'@'%';
GRANT SELECT ON edu_exp3_lab.CourseOffering TO 'edu_exp3_readonly'@'%';
GRANT SELECT ON edu_exp3_lab.OfferingSchedule TO 'edu_exp3_readonly'@'%';
GRANT SELECT ON edu_exp3_lab.v_offering_availability TO 'edu_exp3_readonly'@'%';
GRANT SELECT ON edu_exp3_lab.v_student_transcript TO 'edu_exp3_readonly'@'%';
GRANT SELECT ON edu_exp3_lab.v_student_directory_masked TO 'edu_exp3_readonly'@'%';

GRANT SELECT ON edu_exp3_lab.v_offering_availability TO 'edu_exp3_student'@'%';
GRANT SELECT ON edu_exp3_lab.v_student_transcript TO 'edu_exp3_student'@'%';
GRANT SELECT ON edu_exp3_lab.v_student_directory_masked TO 'edu_exp3_student'@'%';
GRANT EXECUTE ON PROCEDURE edu_exp3_lab.sp_enroll_student TO 'edu_exp3_student'@'%';
GRANT EXECUTE ON PROCEDURE edu_exp3_lab.sp_drop_student TO 'edu_exp3_student'@'%';

GRANT SELECT ON edu_exp3_lab.Course TO 'edu_exp3_teacher'@'%';
GRANT SELECT ON edu_exp3_lab.CourseOffering TO 'edu_exp3_teacher'@'%';
GRANT SELECT ON edu_exp3_lab.OfferingSchedule TO 'edu_exp3_teacher'@'%';
GRANT SELECT ON edu_exp3_lab.SC TO 'edu_exp3_teacher'@'%';
GRANT EXECUTE ON PROCEDURE edu_exp3_lab.sp_publish_grade TO 'edu_exp3_teacher'@'%';

GRANT SELECT, INSERT, UPDATE, DELETE ON edu_exp3_lab.Department TO 'edu_exp3_academic'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON edu_exp3_lab.Student TO 'edu_exp3_academic'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON edu_exp3_lab.Course TO 'edu_exp3_academic'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON edu_exp3_lab.CourseOffering TO 'edu_exp3_academic'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE ON edu_exp3_lab.OfferingSchedule TO 'edu_exp3_academic'@'%';
GRANT SELECT ON edu_exp3_lab.SC TO 'edu_exp3_academic'@'%';
GRANT EXECUTE ON PROCEDURE edu_exp3_lab.sp_enroll_student TO 'edu_exp3_academic'@'%';
GRANT EXECUTE ON PROCEDURE edu_exp3_lab.sp_drop_student TO 'edu_exp3_academic'@'%';
GRANT EXECUTE ON PROCEDURE edu_exp3_lab.sp_publish_grade TO 'edu_exp3_academic'@'%';

GRANT SELECT ON edu_exp3_lab.AuditLog TO 'edu_exp3_auditor'@'%';
GRANT SELECT ON edu_exp3_lab.EnrollmentEvent TO 'edu_exp3_auditor'@'%';
GRANT SELECT ON edu_exp3_lab.SchemaVersion TO 'edu_exp3_auditor'@'%';

SELECT 'foundation_objects' AS check_name,
       (SELECT COUNT(*) FROM information_schema.routines WHERE routine_schema='edu_exp3_lab' AND routine_name IN ('sp_enroll_student','sp_drop_student','sp_publish_grade')) AS procedures,
       (SELECT COUNT(*) FROM information_schema.triggers WHERE trigger_schema='edu_exp3_lab') AS triggers;

SELECT 'account_security' AS check_name,
       (SELECT COUNT(*) FROM UserAccount WHERE password_hash = '{REPLACE_WITH_ARGON2ID_HASH}') AS placeholder_hashes,
       (SELECT COUNT(*) FROM UserAccount WHERE failed_attempts > 20) AS invalid_failed_attempts;
