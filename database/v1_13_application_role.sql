-- 实验三应用层最小权限角色
-- 由数据库管理员执行。此文件不创建带密码的登录用户，密码必须在部署环境外部设置。

USE edu_exp3_lab;

CREATE ROLE IF NOT EXISTS 'edu_exp3_app'@'%';

-- 登录、失败计数和成功登录时间需要访问账号表。
GRANT SELECT, UPDATE ON edu_exp3_lab.UserAccount TO 'edu_exp3_app'@'%';

-- 学生工作台。服务端必须继续使用会话 Sno 进行行级过滤。
GRANT SELECT ON edu_exp3_lab.Student TO 'edu_exp3_app'@'%';
GRANT SELECT ON edu_exp3_lab.SC TO 'edu_exp3_app'@'%';
GRANT SELECT ON edu_exp3_lab.v_offering_availability TO 'edu_exp3_app'@'%';
GRANT SELECT ON edu_exp3_lab.v_student_transcript TO 'edu_exp3_app'@'%';
GRANT EXECUTE ON PROCEDURE edu_exp3_lab.sp_enroll_student TO 'edu_exp3_app'@'%';
GRANT EXECUTE ON PROCEDURE edu_exp3_lab.sp_drop_student TO 'edu_exp3_app'@'%';
GRANT EXECUTE ON PROCEDURE edu_exp3_lab.sp_enroll_student_strict TO 'edu_exp3_app'@'%';
GRANT EXECUTE ON PROCEDURE edu_exp3_lab.sp_drop_student_strict TO 'edu_exp3_app'@'%';

-- 教师工作台。花名册和教学班归属由应用层按当前 teacher_no 校验。
GRANT SELECT ON edu_exp3_lab.Teacher TO 'edu_exp3_app'@'%';
GRANT SELECT ON edu_exp3_lab.OfferingTeacher TO 'edu_exp3_app'@'%';
GRANT SELECT ON edu_exp3_lab.CourseOffering TO 'edu_exp3_app'@'%';
GRANT SELECT ON edu_exp3_lab.Term TO 'edu_exp3_app'@'%';
GRANT SELECT ON edu_exp3_lab.Course TO 'edu_exp3_app'@'%';
GRANT EXECUTE ON PROCEDURE edu_exp3_lab.sp_publish_grade TO 'edu_exp3_app'@'%';
GRANT EXECUTE ON PROCEDURE edu_exp3_lab.sp_publish_grade_strict TO 'edu_exp3_app'@'%';

-- 教务学生档案和审计查询。
GRANT INSERT, UPDATE, DELETE ON edu_exp3_lab.Student TO 'edu_exp3_app'@'%';
GRANT SELECT, INSERT ON edu_exp3_lab.AuditLog TO 'edu_exp3_app'@'%';

SELECT 'application_role' AS check_name,
       (SELECT COUNT(*) FROM information_schema.table_privileges
        WHERE grantee = "'edu_exp3_app'@'%'") AS table_grants;

-- 由部署管理员在机密环境执行，示例不包含真实密码：
-- CREATE USER 'edu_exp3_app_user'@'127.0.0.1' IDENTIFIED BY '<external-secret>';
-- GRANT 'edu_exp3_app'@'%' TO 'edu_exp3_app_user'@'127.0.0.1';
-- SET DEFAULT ROLE 'edu_exp3_app'@'%' TO 'edu_exp3_app_user'@'127.0.0.1';
