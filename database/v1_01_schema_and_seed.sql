CREATE DATABASE edu_exp3_lab
  CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE edu_exp3_lab;
SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

CREATE TABLE Department (
  dept_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  dept_code VARCHAR(20) NOT NULL,
  dept_name VARCHAR(100) NOT NULL,
  is_active TINYINT NOT NULL DEFAULT 1,
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (dept_id),
  UNIQUE KEY uq_department_code (dept_code),
  UNIQUE KEY uq_department_name (dept_name),
  CONSTRAINT ck_department_active CHECK (is_active IN (0, 1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='院系';

CREATE TABLE ClassGroup (
  class_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  class_code VARCHAR(30) NOT NULL,
  dept_id BIGINT UNSIGNED NOT NULL,
  entry_year SMALLINT NOT NULL,
  is_active TINYINT NOT NULL DEFAULT 1,
  PRIMARY KEY (class_id),
  UNIQUE KEY uq_class_code (class_code),
  CONSTRAINT fk_class_dept FOREIGN KEY (dept_id) REFERENCES Department(dept_id)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT ck_class_year CHECK (entry_year BETWEEN 2000 AND 2100),
  CONSTRAINT ck_class_active CHECK (is_active IN (0, 1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='行政班';

CREATE TABLE Student (
  Sno VARCHAR(20) NOT NULL COMMENT '学号，保留前导零',
  Sname VARCHAR(50) NOT NULL COMMENT '姓名',
  Ssex VARCHAR(8) NOT NULL DEFAULT '未说明',
  birth_date DATE NULL,
  dept_id BIGINT UNSIGNED NOT NULL,
  class_id BIGINT UNSIGNED NULL,
  student_status VARCHAR(12) NOT NULL DEFAULT '在读',
  email VARCHAR(120) NULL,
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  updated_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
  PRIMARY KEY (Sno),
  UNIQUE KEY uq_student_email (email),
  KEY idx_student_dept_status (dept_id, student_status),
  CONSTRAINT fk_student_dept FOREIGN KEY (dept_id) REFERENCES Department(dept_id)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_student_class FOREIGN KEY (class_id) REFERENCES ClassGroup(class_id)
    ON DELETE SET NULL ON UPDATE RESTRICT,
  CONSTRAINT ck_student_name CHECK (CHAR_LENGTH(TRIM(Sname)) > 0),
  CONSTRAINT ck_student_sex CHECK (Ssex IN ('男', '女', '其他', '未说明')),
  CONSTRAINT ck_student_status CHECK (student_status IN ('在读', '休学', '毕业', '离校'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='学生，实验要求核心表';

CREATE TABLE Teacher (
  teacher_no VARCHAR(20) NOT NULL,
  teacher_name VARCHAR(50) NOT NULL,
  dept_id BIGINT UNSIGNED NOT NULL,
  email VARCHAR(120) NULL,
  teacher_status VARCHAR(12) NOT NULL DEFAULT '在职',
  PRIMARY KEY (teacher_no),
  UNIQUE KEY uq_teacher_email (email),
  CONSTRAINT fk_teacher_dept FOREIGN KEY (dept_id) REFERENCES Department(dept_id)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT ck_teacher_name CHECK (CHAR_LENGTH(TRIM(teacher_name)) > 0),
  CONSTRAINT ck_teacher_status CHECK (teacher_status IN ('在职', '离职', '停用'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='教师';

CREATE TABLE Course (
  Cno VARCHAR(20) NOT NULL COMMENT '课程代码',
  Cname VARCHAR(100) NOT NULL COMMENT '课程名称',
  Ccredit DECIMAL(3,1) NOT NULL COMMENT '学分',
  total_hours SMALLINT NOT NULL DEFAULT 0,
  dept_id BIGINT UNSIGNED NOT NULL,
  course_status VARCHAR(12) NOT NULL DEFAULT '启用',
  PRIMARY KEY (Cno),
  KEY idx_course_dept_status (dept_id, course_status),
  CONSTRAINT fk_course_dept FOREIGN KEY (dept_id) REFERENCES Department(dept_id)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT ck_course_name CHECK (CHAR_LENGTH(TRIM(Cname)) > 0),
  CONSTRAINT ck_course_credit CHECK (Ccredit > 0 AND Ccredit <= 10),
  CONSTRAINT ck_course_hours CHECK (total_hours >= 0 AND total_hours <= 500),
  CONSTRAINT ck_course_status CHECK (course_status IN ('启用', '停用', '归档'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='课程目录，实验要求核心表';

CREATE TABLE Term (
  term_code VARCHAR(20) NOT NULL,
  term_name VARCHAR(60) NOT NULL,
  start_date DATE NOT NULL,
  end_date DATE NOT NULL,
  selection_start DATETIME NOT NULL,
  selection_end DATETIME NOT NULL,
  term_status VARCHAR(12) NOT NULL DEFAULT '未开始',
  PRIMARY KEY (term_code),
  CONSTRAINT ck_term_dates CHECK (end_date >= start_date),
  CONSTRAINT ck_term_selection_window CHECK (selection_end >= selection_start),
  CONSTRAINT ck_term_status CHECK (term_status IN ('未开始', '选课中', '进行中', '已结束', '归档'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='学期';

CREATE TABLE CourseOffering (
  offering_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  term_code VARCHAR(20) NOT NULL,
  Cno VARCHAR(20) NOT NULL,
  section_code VARCHAR(20) NOT NULL,
  capacity INT UNSIGNED NOT NULL,
  offering_status VARCHAR(12) NOT NULL DEFAULT '开放',
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (offering_id),
  UNIQUE KEY uq_offering_section (term_code, Cno, section_code),
  KEY idx_offering_term_status (term_code, offering_status),
  CONSTRAINT fk_offering_term FOREIGN KEY (term_code) REFERENCES Term(term_code)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_offering_course FOREIGN KEY (Cno) REFERENCES Course(Cno)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT ck_offering_capacity CHECK (capacity > 0),
  CONSTRAINT ck_offering_status CHECK (offering_status IN ('草稿', '开放', '关闭', '取消'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='学期中的具体教学班';

CREATE TABLE OfferingTeacher (
  offering_id BIGINT UNSIGNED NOT NULL,
  teacher_no VARCHAR(20) NOT NULL,
  is_primary TINYINT NOT NULL DEFAULT 0,
  assigned_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (offering_id, teacher_no),
  CONSTRAINT fk_offering_teacher_offering FOREIGN KEY (offering_id) REFERENCES CourseOffering(offering_id)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_offering_teacher_teacher FOREIGN KEY (teacher_no) REFERENCES Teacher(teacher_no)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT ck_offering_teacher_primary CHECK (is_primary IN (0, 1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='教学班教师分配';

CREATE TABLE OfferingSchedule (
  schedule_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  offering_id BIGINT UNSIGNED NOT NULL,
  weekday TINYINT UNSIGNED NOT NULL,
  start_period TINYINT UNSIGNED NOT NULL,
  end_period TINYINT UNSIGNED NOT NULL,
  room VARCHAR(50) NOT NULL,
  PRIMARY KEY (schedule_id),
  UNIQUE KEY uq_offering_schedule (offering_id, weekday, start_period, end_period, room),
  KEY idx_schedule_room_time (room, weekday, start_period, end_period),
  CONSTRAINT fk_schedule_offering FOREIGN KEY (offering_id) REFERENCES CourseOffering(offering_id)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT ck_schedule_weekday CHECK (weekday BETWEEN 1 AND 7),
  CONSTRAINT ck_schedule_period CHECK (start_period > 0 AND end_period >= start_period AND end_period <= 20),
  CONSTRAINT ck_schedule_room CHECK (CHAR_LENGTH(TRIM(room)) > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='教学班上课安排';

CREATE TABLE StudentTermGuard (
  Sno VARCHAR(20) NOT NULL,
  term_code VARCHAR(20) NOT NULL,
  version_no INT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (Sno, term_code),
  CONSTRAINT fk_guard_student FOREIGN KEY (Sno) REFERENCES Student(Sno)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_guard_term FOREIGN KEY (term_code) REFERENCES Term(term_code)
    ON DELETE RESTRICT ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='选课事务锁定行';

CREATE TABLE SC (
  Sno VARCHAR(20) NOT NULL COMMENT '学号',
  offering_id BIGINT UNSIGNED NOT NULL COMMENT '教学班，不直接指向课程目录',
  enrollment_status VARCHAR(12) NOT NULL DEFAULT '在读',
  enrolled_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  dropped_at DATETIME(3) NULL,
  score DECIMAL(5,2) NULL COMMENT '百分制成绩，NULL表示尚未录入',
  grade_status VARCHAR(12) NOT NULL DEFAULT '未录入',
  published_at DATETIME(3) NULL,
  grade_version INT UNSIGNED NOT NULL DEFAULT 0,
  PRIMARY KEY (Sno, offering_id),
  KEY idx_sc_offering_status (offering_id, enrollment_status),
  KEY idx_sc_student_status (Sno, enrollment_status),
  CONSTRAINT fk_sc_student FOREIGN KEY (Sno) REFERENCES Student(Sno)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_sc_offering FOREIGN KEY (offering_id) REFERENCES CourseOffering(offering_id)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT ck_sc_status CHECK (enrollment_status IN ('在读', '退选', '完成')),
  CONSTRAINT ck_sc_drop_time CHECK ((enrollment_status = '退选' AND dropped_at IS NOT NULL) OR (enrollment_status <> '退选' AND dropped_at IS NULL)),
  CONSTRAINT ck_sc_score CHECK (score IS NULL OR score BETWEEN 0 AND 100),
  CONSTRAINT ck_sc_grade_status CHECK (grade_status IN ('未录入', '草稿', '已发布', '更正')),
  CONSTRAINT ck_sc_published_score CHECK (grade_status NOT IN ('已发布', '更正') OR score IS NOT NULL),
  CONSTRAINT ck_sc_published_time CHECK ((grade_status IN ('已发布', '更正') AND published_at IS NOT NULL) OR (grade_status IN ('未录入', '草稿') AND published_at IS NULL)),
  CONSTRAINT ck_sc_completed_grade CHECK (enrollment_status <> '完成' OR grade_status IN ('已发布', '更正'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='选课及该次修读成绩，实验要求核心表';

CREATE TABLE EnrollmentEvent (
  event_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  Sno VARCHAR(20) NOT NULL,
  offering_id BIGINT UNSIGNED NOT NULL,
  event_type VARCHAR(12) NOT NULL,
  operator_name VARCHAR(80) NOT NULL,
  reason VARCHAR(255) NULL,
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (event_id),
  KEY idx_enrollment_event_lookup (Sno, offering_id, created_at),
  CONSTRAINT fk_event_student FOREIGN KEY (Sno) REFERENCES Student(Sno)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_event_offering FOREIGN KEY (offering_id) REFERENCES CourseOffering(offering_id)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT ck_event_type CHECK (event_type IN ('选课', '退选', '完成', '成绩发布', '成绩更正'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='选课和成绩事件历史';

CREATE TABLE UserAccount (
  user_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  username VARCHAR(80) NOT NULL,
  password_hash VARCHAR(255) NOT NULL,
  user_role VARCHAR(20) NOT NULL,
  Sno VARCHAR(20) NULL,
  teacher_no VARCHAR(20) NULL,
  is_active TINYINT NOT NULL DEFAULT 1,
  password_changed_at DATETIME(3) NULL,
  failed_attempts SMALLINT UNSIGNED NOT NULL DEFAULT 0,
  locked_until DATETIME(3) NULL,
  last_login_at DATETIME(3) NULL,
  last_login_ip VARBINARY(16) NULL,
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (user_id),
  UNIQUE KEY uq_user_username (username),
  UNIQUE KEY uq_user_student (Sno),
  UNIQUE KEY uq_user_teacher (teacher_no),
  CONSTRAINT fk_user_student FOREIGN KEY (Sno) REFERENCES Student(Sno)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT fk_user_teacher FOREIGN KEY (teacher_no) REFERENCES Teacher(teacher_no)
    ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT ck_user_role_binding CHECK (
    (user_role = '学生' AND Sno IS NOT NULL AND teacher_no IS NULL) OR
    (user_role = '教师' AND Sno IS NULL AND teacher_no IS NOT NULL) OR
    (user_role IN ('院系教务', '校级教务', '系统运维') AND Sno IS NULL AND teacher_no IS NULL)
  ),
  CONSTRAINT ck_user_active CHECK (is_active IN (0, 1)),
  CONSTRAINT ck_user_failed_attempts CHECK (failed_attempts <= 20)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='应用账号映射，密码只存安全散列';

CREATE TABLE AuditLog (
  log_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  actor_user_id BIGINT UNSIGNED NULL,
  action_name VARCHAR(40) NOT NULL,
  entity_name VARCHAR(60) NOT NULL,
  record_key VARCHAR(200) NOT NULL,
  request_id CHAR(36) NULL,
  source_ip VARBINARY(16) NULL,
  before_data JSON NULL,
  after_data JSON NULL,
  prev_hash BINARY(32) NULL,
  entry_hash BINARY(32) NULL,
  created_at DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
  PRIMARY KEY (log_id),
  KEY idx_audit_entity_time (entity_name, record_key, created_at),
  KEY idx_audit_actor_time (actor_user_id, created_at),
  KEY idx_audit_request (request_id),
  CONSTRAINT fk_audit_actor FOREIGN KEY (actor_user_id) REFERENCES UserAccount(user_id)
    ON DELETE SET NULL ON UPDATE RESTRICT
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='关键业务审计';

INSERT INTO Department (dept_code, dept_name) VALUES
('CS', '计算机学院'), ('MATH', '数学科学学院'), ('IS', '信息科学学院');

INSERT INTO ClassGroup (class_code, dept_id, entry_year) VALUES
('CS2401', (SELECT dept_id FROM Department WHERE dept_code = 'CS'), 2024),
('CS2402', (SELECT dept_id FROM Department WHERE dept_code = 'CS'), 2024),
('MATH2401', (SELECT dept_id FROM Department WHERE dept_code = 'MATH'), 2024);

INSERT INTO Student (Sno, Sname, Ssex, birth_date, dept_id, class_id, student_status, email) VALUES
('2024001001', '陈宇', '男', '2005-03-12', (SELECT dept_id FROM Department WHERE dept_code = 'CS'), (SELECT class_id FROM ClassGroup WHERE class_code = 'CS2401'), '在读', 'chenyu@example.invalid'),
('2024001002', '林悦', '女', '2005-08-21', (SELECT dept_id FROM Department WHERE dept_code = 'CS'), (SELECT class_id FROM ClassGroup WHERE class_code = 'CS2401'), '在读', 'linyue@example.invalid'),
('2024001003', '王浩', '男', '2004-11-08', (SELECT dept_id FROM Department WHERE dept_code = 'MATH'), (SELECT class_id FROM ClassGroup WHERE class_code = 'MATH2401'), '在读', 'wanghao@example.invalid'),
('2024001004', '周宁', '女', '2005-05-30', (SELECT dept_id FROM Department WHERE dept_code = 'CS'), (SELECT class_id FROM ClassGroup WHERE class_code = 'CS2402'), '在读', 'zhouning@example.invalid'),
('2024001005', '李晨', '男', '2005-01-19', (SELECT dept_id FROM Department WHERE dept_code = 'IS'), NULL, '在读', 'lichen@example.invalid'),
('2024001006', '赵妍', '女', '2004-09-02', (SELECT dept_id FROM Department WHERE dept_code = 'MATH'), (SELECT class_id FROM ClassGroup WHERE class_code = 'MATH2401'), '在读', 'zhaoyan@example.invalid'),
('2024001007', '黄思远', '男', '2005-06-17', (SELECT dept_id FROM Department WHERE dept_code = 'CS'), (SELECT class_id FROM ClassGroup WHERE class_code = 'CS2402'), '在读', 'huangsy@example.invalid'),
('2024001008', '何雨桐', '女', '2005-10-11', (SELECT dept_id FROM Department WHERE dept_code = 'IS'), NULL, '在读', 'heyutong@example.invalid');

INSERT INTO Teacher (teacher_no, teacher_name, dept_id, email) VALUES
('T1001', '李老师', (SELECT dept_id FROM Department WHERE dept_code = 'CS'), 'lit@example.invalid'),
('T1002', '张老师', (SELECT dept_id FROM Department WHERE dept_code = 'CS'), 'zhangt@example.invalid'),
('T2001', '刘老师', (SELECT dept_id FROM Department WHERE dept_code = 'MATH'), 'liut@example.invalid'),
('T3001', '孙老师', (SELECT dept_id FROM Department WHERE dept_code = 'IS'), 'sunt@example.invalid');

INSERT INTO Course (Cno, Cname, Ccredit, total_hours, dept_id) VALUES
('C001', '数据库系统', 3.0, 48, (SELECT dept_id FROM Department WHERE dept_code = 'CS')),
('C002', '数据结构', 4.0, 64, (SELECT dept_id FROM Department WHERE dept_code = 'CS')),
('C003', '高等数学', 5.0, 80, (SELECT dept_id FROM Department WHERE dept_code = 'MATH')),
('C004', '大学英语', 2.0, 32, (SELECT dept_id FROM Department WHERE dept_code = 'IS')),
('C005', 'Java程序设计', 3.0, 48, (SELECT dept_id FROM Department WHERE dept_code = 'CS')),
('C006', '操作系统', 4.0, 64, (SELECT dept_id FROM Department WHERE dept_code = 'CS'));

INSERT INTO Term (term_code, term_name, start_date, end_date, selection_start, selection_end, term_status) VALUES
('2026-FALL', '2026-2027学年秋季学期', '2026-09-01', '2027-01-15', '2026-08-20 08:00:00', '2026-09-10 23:59:59', '进行中'),
('2027-SPRING', '2026-2027学年春季学期', '2027-02-22', '2027-07-10', '2027-01-15 08:00:00', '2027-02-28 23:59:59', '未开始');

INSERT INTO CourseOffering (term_code, Cno, section_code, capacity, offering_status) VALUES
('2026-FALL', 'C001', 'A', 3, '开放'),
('2026-FALL', 'C001', 'B', 2, '开放'),
('2026-FALL', 'C002', 'A', 4, '开放'),
('2026-FALL', 'C003', 'A', 5, '开放'),
('2026-FALL', 'C004', 'A', 4, '开放'),
('2026-FALL', 'C005', 'A', 3, '开放'),
('2027-SPRING', 'C001', 'A', 3, '草稿');

INSERT INTO OfferingTeacher (offering_id, teacher_no, is_primary) VALUES
((SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C001' AND section_code='A'), 'T1001', 1),
((SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C001' AND section_code='B'), 'T1002', 1),
((SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C002' AND section_code='A'), 'T1002', 1),
((SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C003' AND section_code='A'), 'T2001', 1),
((SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C004' AND section_code='A'), 'T3001', 1),
((SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C005' AND section_code='A'), 'T1001', 1);

INSERT INTO OfferingSchedule (offering_id, weekday, start_period, end_period, room) VALUES
((SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C001' AND section_code='A'), 3, 3, 4, 'A101'),
((SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C001' AND section_code='B'), 4, 5, 6, 'A102'),
((SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C002' AND section_code='A'), 2, 1, 2, 'A103'),
((SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C003' AND section_code='A'), 1, 3, 4, 'B201'),
((SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C004' AND section_code='A'), 5, 1, 2, 'C101'),
((SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C005' AND section_code='A'), 4, 1, 2, 'A104');

INSERT INTO StudentTermGuard (Sno, term_code)
SELECT s.Sno, t.term_code FROM Student s CROSS JOIN Term t;

INSERT INTO SC (Sno, offering_id, enrollment_status, enrolled_at, score, grade_status, published_at) VALUES
('2024001001', (SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C001' AND section_code='A'), '完成', '2026-08-21 09:00:00.000', 88.00, '已发布', '2027-01-20 10:00:00.000'),
('2024001002', (SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C001' AND section_code='A'), '完成', '2026-08-21 09:01:00.000', 92.00, '已发布', '2027-01-20 10:00:00.000'),
('2024001003', (SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C001' AND section_code='A'), '在读', '2026-08-21 09:02:00.000', NULL, '未录入', NULL),
('2024001004', (SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C001' AND section_code='B'), '在读', '2026-08-21 09:03:00.000', 59.00, '草稿', NULL),
('2024001005', (SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C002' AND section_code='A'), '完成', '2026-08-21 09:04:00.000', 81.00, '已发布', '2027-01-20 10:00:00.000'),
('2024001006', (SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C003' AND section_code='A'), '完成', '2026-08-21 09:05:00.000', 95.00, '已发布', '2027-01-20 10:00:00.000'),
('2024001007', (SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C004' AND section_code='A'), '完成', '2026-08-21 09:06:00.000', 87.00, '已发布', '2027-01-20 10:00:00.000'),
('2024001008', (SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C005' AND section_code='A'), '在读', '2026-08-21 09:07:00.000', NULL, '草稿', NULL);

INSERT INTO EnrollmentEvent (Sno, offering_id, event_type, operator_name, reason) SELECT Sno, offering_id, '选课', 'seed', '初始种子数据' FROM SC;

-- 演示账号只使用不可登录的占位散列，应用接入前必须替换为 Argon2id/bcrypt 散列。
INSERT INTO UserAccount (username, password_hash, user_role, Sno) VALUES
('student.2024001001', '{REPLACE_WITH_ARGON2ID_HASH}', '学生', '2024001001');
INSERT INTO UserAccount (username, password_hash, user_role, teacher_no) VALUES
('teacher.T1001', '{REPLACE_WITH_ARGON2ID_HASH}', '教师', 'T1001');
INSERT INTO UserAccount (username, password_hash, user_role) VALUES
('academic_admin', '{REPLACE_WITH_ARGON2ID_HASH}', '校级教务');

CREATE VIEW v_offering_availability AS
SELECT co.offering_id, co.term_code, co.Cno, c.Cname, co.section_code, co.capacity,
       COALESCE(SUM(CASE WHEN sc.enrollment_status IN ('在读','完成') THEN 1 ELSE 0 END), 0) AS enrolled_count,
       co.capacity - COALESCE(SUM(CASE WHEN sc.enrollment_status IN ('在读','完成') THEN 1 ELSE 0 END), 0) AS seats_left,
       co.offering_status
FROM CourseOffering co
JOIN Course c ON c.Cno = co.Cno
LEFT JOIN SC sc ON sc.offering_id = co.offering_id
GROUP BY co.offering_id, co.term_code, co.Cno, c.Cname, co.section_code, co.capacity, co.offering_status;

CREATE VIEW v_student_transcript AS
SELECT sc.Sno, s.Sname, t.term_code, t.term_name, co.offering_id, co.Cno, c.Cname,
       c.Ccredit, co.section_code, sc.enrollment_status, sc.score, sc.grade_status, sc.published_at
FROM SC sc
JOIN Student s ON s.Sno = sc.Sno
JOIN CourseOffering co ON co.offering_id = sc.offering_id
JOIN Course c ON c.Cno = co.Cno
JOIN Term t ON t.term_code = co.term_code;

-- 结构与种子完成后的快速核对
SELECT 'seed_counts' AS check_name,
       (SELECT COUNT(*) FROM Department) AS departments,
       (SELECT COUNT(*) FROM Student) AS students,
       (SELECT COUNT(*) FROM Course) AS courses,
       (SELECT COUNT(*) FROM Term) AS terms,
       (SELECT COUNT(*) FROM CourseOffering) AS offerings,
       (SELECT COUNT(*) FROM SC) AS enrollments;
SELECT * FROM v_offering_availability ORDER BY term_code, Cno, section_code;
