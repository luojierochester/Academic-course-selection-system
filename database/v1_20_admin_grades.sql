-- 实验三：在校级教务的教师档案中录入和更正成绩。
USE edu_exp3_lab;
SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

DROP PROCEDURE IF EXISTS sp_admin_save_grade;
DELIMITER $$
CREATE PROCEDURE sp_admin_save_grade(
  IN p_actor_id BIGINT UNSIGNED,
  IN p_request_id CHAR(36),
  IN p_source_ip VARCHAR(45),
  IN p_teacher_no VARCHAR(20),
  IN p_offering_id BIGINT UNSIGNED,
  IN p_sno VARCHAR(20),
  IN p_score_text VARCHAR(32),
  IN p_expected_version BIGINT
)
SQL SECURITY DEFINER
MODIFIES SQL DATA
BEGIN
  DECLARE v_operator VARCHAR(80) DEFAULT NULL;
  DECLARE v_assigned VARCHAR(20) DEFAULT NULL;
  DECLARE v_status VARCHAR(12) DEFAULT NULL;
  DECLARE v_grade_status VARCHAR(12);
  DECLARE v_version INT UNSIGNED;
  DECLARE v_old_score DECIMAL(5,2);
  DECLARE v_score DECIMAL(5,2);
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    SET @edu_exp3_actor_user_id = NULL, @edu_exp3_request_id = NULL,
        @edu_exp3_operator_name = NULL, @edu_exp3_source_ip = NULL;
    RESIGNAL;
  END;

  IF p_score_text IS NULL OR NOT REGEXP_LIKE(p_score_text, '^[0-9]{1,3}([.][0-9]{1,2})?$', 'c')
     OR p_expected_version IS NULL OR p_expected_version NOT BETWEEN 0 AND 4294967295 THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 30105, MESSAGE_TEXT = '成绩或版本格式无效';
  END IF;
  SET v_score = CAST(p_score_text AS DECIMAL(5,2));
  IF v_score > 100 THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 30105, MESSAGE_TEXT = '成绩须在 0 至 100 之间';
  END IF;

  START TRANSACTION;
  SELECT username INTO v_operator FROM UserAccount
    WHERE user_id = p_actor_id AND user_role = '校级教务' AND is_active = 1
      AND (locked_until IS NULL OR locked_until <= CURRENT_TIMESTAMP(3)) FOR SHARE;
  IF v_operator IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 30101, MESSAGE_TEXT = '只有有效的校级教务账号可以修改成绩';
  END IF;
  SELECT teacher_no INTO v_assigned FROM OfferingTeacher
    WHERE offering_id = p_offering_id AND teacher_no = p_teacher_no FOR SHARE;
  IF v_assigned IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 30102, MESSAGE_TEXT = '该教师没有此教学班';
  END IF;
  SELECT enrollment_status, grade_status, grade_version, score INTO v_status, v_grade_status, v_version, v_old_score
    FROM SC WHERE offering_id = p_offering_id AND Sno = p_sno FOR UPDATE;
  IF v_status IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 30102, MESSAGE_TEXT = '此教学班没有该学生的选课记录';
  END IF;
  IF v_status NOT IN ('在读', '完成') THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 30103, MESSAGE_TEXT = '退选记录不能录入或更正成绩';
  END IF;
  IF v_version <> p_expected_version THEN
    SIGNAL SQLSTATE '45000' SET MYSQL_ERRNO = 30104, MESSAGE_TEXT = '成绩已被更新，请刷新花名册并核对最新成绩';
  END IF;

  IF NOT (v_score <=> v_old_score) OR v_grade_status NOT IN ('已发布', '更正') THEN
    SET @edu_exp3_actor_user_id = p_actor_id, @edu_exp3_request_id = p_request_id,
        @edu_exp3_operator_name = v_operator, @edu_exp3_source_ip = p_source_ip;
    SET v_version = v_version + 1;
    SET v_grade_status = IF(v_grade_status IN ('已发布', '更正'), '更正', '已发布');
    -- 更新触发器在同一事务中记录操作人、请求编号、更正前后的分数和成绩状态。
    UPDATE SC SET score = v_score, grade_status = v_grade_status,
      published_at = CURRENT_TIMESTAMP(3), grade_version = v_version
      WHERE offering_id = p_offering_id AND Sno = p_sno;
  END IF;
  COMMIT;
  SET @edu_exp3_actor_user_id = NULL, @edu_exp3_request_id = NULL,
      @edu_exp3_operator_name = NULL, @edu_exp3_source_ip = NULL;
  SELECT p_sno AS Sno, p_offering_id AS offering_id, v_score AS score,
         v_grade_status AS grade_status, v_version AS grade_version;
END$$
DELIMITER ;

GRANT SELECT ON edu_exp3_lab.Department TO 'edu_exp3_app'@'%';
GRANT EXECUTE ON PROCEDURE edu_exp3_lab.sp_admin_save_grade TO 'edu_exp3_app'@'%';

INSERT INTO SchemaVersion (version_no, description, script_name, checksum_sha256, applied_by)
SELECT '1.5.0', '校级教务教师档案与带版本校验的成绩更正', 'v1_20_admin_grades.sql',
       UPPER(SHA2(routine_definition, 256)), CURRENT_USER()
FROM information_schema.routines WHERE routine_schema = DATABASE() AND routine_name = 'sp_admin_save_grade'
ON DUPLICATE KEY UPDATE description = VALUES(description), script_name = VALUES(script_name), checksum_sha256 = VALUES(checksum_sha256);
