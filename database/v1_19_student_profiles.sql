-- 学生档案。已有出生日期按周岁计算；只申报年龄的学生保留其原始申报值。
-- 旧档案的生日缺失或超龄时保留原始资料；下方清单列出待核对学号，补正后可保存。
USE edu_exp3_lab;
SET NAMES utf8mb4;

DELIMITER $$
DROP PROCEDURE IF EXISTS sp_migrate_student_profile_19$$
CREATE PROCEDURE sp_migrate_student_profile_19()
BEGIN
  IF EXISTS (SELECT 1 FROM Student WHERE CHAR_LENGTH(Sno) NOT BETWEEN 8 AND 13
             OR REGEXP_LIKE(Sno, '[^0-9]', 'c')) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '已有学生学号不符合 8–13 位数字格式，请先核对原始档案';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                 WHERE table_schema = DATABASE() AND table_name = 'Student' AND column_name = 'reported_age') THEN
    ALTER TABLE Student ADD COLUMN reported_age DECIMAL(12,8) NULL
      COMMENT '无出生日期时登记的整数周岁' AFTER birth_date;
  END IF;
END$$
CALL sp_migrate_student_profile_19()$$
DROP PROCEDURE sp_migrate_student_profile_19$$

CREATE PROCEDURE IF NOT EXISTS sp_validate_student_profile_19(
  IN p_sno VARCHAR(20), IN p_birth_date DATE, IN p_reported_age DECIMAL(12,8),
  IN p_dept_id BIGINT UNSIGNED, IN p_new_assignment BOOLEAN
)
READS SQL DATA
BEGIN
  DECLARE v_age DECIMAL(12,8);
  DECLARE v_dept_active TINYINT DEFAULT NULL;
  IF p_sno IS NULL OR CHAR_LENGTH(p_sno) NOT BETWEEN 8 AND 13 OR REGEXP_LIKE(p_sno, '[^0-9]', 'c') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '输入不符合要求：学号必须为 8–13 位数字';
  END IF;
  IF p_birth_date IS NOT NULL AND p_reported_age IS NOT NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '已有出生日期，年龄须根据出生日期计算';
  END IF;
  SET v_age = COALESCE(TIMESTAMPDIFF(YEAR, p_birth_date, CURRENT_DATE), p_reported_age);
  IF v_age IS NULL OR v_age NOT BETWEEN 18 AND 30 OR FLOOR(v_age) <> v_age THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '输入不符合要求：年龄必须为 18–30 岁的整数';
  END IF;
  IF p_new_assignment THEN
    SELECT is_active INTO v_dept_active FROM Department WHERE dept_id = p_dept_id FOR SHARE;
    IF COALESCE(v_dept_active, 0) <> 1 THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '输入不符合要求：请选择有效的在用院系';
    END IF;
  END IF;
END$$

CREATE TRIGGER IF NOT EXISTS trg_student_profile_insert_19 BEFORE INSERT ON Student
FOR EACH ROW
BEGIN
  CALL sp_validate_student_profile_19(NEW.Sno, NEW.birth_date, NEW.reported_age, NEW.dept_id, TRUE);
END$$
CREATE TRIGGER IF NOT EXISTS trg_student_profile_update_19 BEFORE UPDATE ON Student
FOR EACH ROW
BEGIN
  CALL sp_validate_student_profile_19(NEW.Sno, NEW.birth_date, NEW.reported_age, NEW.dept_id,
                                      NOT (NEW.dept_id <=> OLD.dept_id));
END$$
DELIMITER ;

GRANT SELECT ON edu_exp3_lab.Department TO 'edu_exp3_app'@'%';

SELECT Sno AS student_no_to_review FROM Student
WHERE COALESCE(TIMESTAMPDIFF(YEAR, birth_date, CURRENT_DATE), reported_age) IS NULL
   OR COALESCE(TIMESTAMPDIFF(YEAR, birth_date, CURRENT_DATE), reported_age) NOT BETWEEN 18 AND 30
ORDER BY Sno;

-- 校验方式与 1.2.0 一致，计算时以规范化占位符代替下方散列。
INSERT INTO SchemaVersion (version_no, description, script_name, checksum_sha256, applied_by)
VALUES ('1.4.0', '学生学号和周岁约束、院系选择与出生日期兼容', 'v1_19_student_profiles.sql', '1336E2CB87657A9BE19BB0D881C1CA9ED4682E4FEF1C33314ADF0687B168D7FB', CURRENT_USER())
ON DUPLICATE KEY UPDATE description = VALUES(description), script_name = VALUES(script_name), checksum_sha256 = VALUES(checksum_sha256);
