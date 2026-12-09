SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci;

-- 准备 SQL-15 的审计样本。
INSERT INTO AuditLog (action_name,entity_name,record_key,request_id) VALUES ('REPORT_DB_CHECK','Student','2024001001',UUID());

-- SQL-01 学生基础列表
SELECT Sno, Sname, Ssex, student_status FROM Student ORDER BY Sno;

-- SQL-02 按姓名或学号检索学生
SET @keyword = '2024001';
SELECT Sno, Sname, dept_id, student_status FROM Student
WHERE Sno LIKE CONCAT('%', @keyword, '%') OR Sname LIKE CONCAT('%', @keyword, '%')
ORDER BY Sno;

-- SQL-03 各院系在读学生数
SELECT d.dept_code, d.dept_name, COUNT(s.Sno) AS active_students
FROM Department d LEFT JOIN Student s ON s.dept_id = d.dept_id AND s.student_status = '在读'
GROUP BY d.dept_id, d.dept_code, d.dept_name ORDER BY active_students DESC, d.dept_code;

-- SQL-04 课程目录查询
SELECT Cno, Cname, Ccredit, total_hours, course_status
FROM Course WHERE course_status = '启用' ORDER BY Cno;

-- SQL-05 查询当前学期教学班
SELECT co.offering_id, co.term_code, co.Cno, c.Cname, co.section_code, co.capacity, co.offering_status
FROM CourseOffering co JOIN Course c ON c.Cno = co.Cno
WHERE co.term_code = '2026-FALL' ORDER BY co.Cno, co.section_code;

-- SQL-06 查询教学班与教师、剩余容量
SELECT v.offering_id, v.Cno, v.Cname, v.section_code, v.capacity, v.enrolled_count, v.seats_left,
       GROUP_CONCAT(t.teacher_name ORDER BY t.teacher_no SEPARATOR '、') AS teachers
FROM v_offering_availability v
LEFT JOIN OfferingTeacher ot ON ot.offering_id = v.offering_id
LEFT JOIN Teacher t ON t.teacher_no = ot.teacher_no
WHERE v.term_code = '2026-FALL'
GROUP BY v.offering_id, v.Cno, v.Cname, v.section_code, v.capacity, v.enrolled_count, v.seats_left
ORDER BY v.Cno, v.section_code;

-- SQL-07 查询某学生课表
SET @student_no = '2024001001';
SELECT s.Sno, s.Sname, co.Cno, c.Cname, co.section_code, os.weekday, os.start_period, os.end_period, os.room
FROM SC sc JOIN Student s ON s.Sno = sc.Sno
JOIN CourseOffering co ON co.offering_id = sc.offering_id
JOIN Course c ON c.Cno = co.Cno
LEFT JOIN OfferingSchedule os ON os.offering_id = co.offering_id
WHERE sc.Sno = @student_no AND sc.enrollment_status IN ('在读','完成')
ORDER BY os.weekday, os.start_period;

-- SQL-08 查询教学班花名册
SET @offering_id = (SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C001' AND section_code='A');
SELECT sc.Sno, s.Sname, s.dept_id, sc.enrollment_status, sc.grade_status, sc.score
FROM SC sc JOIN Student s ON s.Sno = sc.Sno
WHERE sc.offering_id = @offering_id ORDER BY sc.Sno;

-- SQL-09 查询某学生成绩单，仅展示已发布成绩
SELECT Sno, Sname, term_name, Cno, Cname, Ccredit, score, grade_status
FROM v_student_transcript WHERE Sno = '2024001001' AND grade_status IN ('已发布','更正')
ORDER BY term_code, Cno;

-- SQL-10 各课程已发布成绩均分与通过率
SELECT c.Cno, c.Cname, COUNT(sc.score) AS graded_count,
       ROUND(AVG(sc.score), 2) AS average_score,
       ROUND(100 * SUM(CASE WHEN sc.score >= 60 THEN 1 ELSE 0 END) / NULLIF(COUNT(sc.score), 0), 2) AS pass_rate_pct
FROM Course c JOIN CourseOffering co ON co.Cno = c.Cno
JOIN SC sc ON sc.offering_id = co.offering_id AND sc.grade_status IN ('已发布','更正')
GROUP BY c.Cno, c.Cname ORDER BY c.Cno;

-- SQL-11 查询尚无有效选课的学生
SELECT s.Sno, s.Sname FROM Student s
LEFT JOIN SC sc ON sc.Sno = s.Sno AND sc.enrollment_status IN ('在读','完成')
WHERE sc.Sno IS NULL ORDER BY s.Sno;

-- SQL-12 按学生统计已修学分与有效选课数
SELECT s.Sno, s.Sname, COUNT(sc.offering_id) AS completed_or_active_courses,
       COALESCE(SUM(CASE WHEN sc.enrollment_status='完成' THEN c.Ccredit ELSE 0 END),0) AS completed_credits
FROM Student s LEFT JOIN SC sc ON sc.Sno=s.Sno AND sc.enrollment_status IN ('在读','完成')
LEFT JOIN CourseOffering co ON co.offering_id=sc.offering_id
LEFT JOIN Course c ON c.Cno=co.Cno
GROUP BY s.Sno, s.Sname ORDER BY completed_credits DESC, s.Sno;

-- SQL-13 检查同一学生在同一学期的排课时间冲突
SELECT a.Sno, ta.term_code, a.offering_id AS offering_a, b.offering_id AS offering_b,
       sa.weekday, sa.start_period AS a_start, sa.end_period AS a_end,
       sb.start_period AS b_start, sb.end_period AS b_end
FROM SC a JOIN SC b ON a.Sno=b.Sno AND a.offering_id < b.offering_id
JOIN CourseOffering oa ON oa.offering_id=a.offering_id
JOIN CourseOffering ob ON ob.offering_id=b.offering_id AND ob.term_code=oa.term_code
JOIN OfferingSchedule sa ON sa.offering_id=oa.offering_id
JOIN OfferingSchedule sb ON sb.offering_id=ob.offering_id AND sb.weekday=sa.weekday
JOIN Term ta ON ta.term_code=oa.term_code
WHERE a.enrollment_status IN ('在读','完成') AND b.enrollment_status IN ('在读','完成')
  AND sa.start_period <= sb.end_period AND sb.start_period <= sa.end_period;

-- SQL-14 检查跨学期重复修读课程
SELECT sc.Sno, c.Cno, c.Cname, COUNT(DISTINCT co.term_code) AS terms_taken,
       GROUP_CONCAT(DISTINCT co.term_code ORDER BY co.term_code) AS terms
FROM SC sc JOIN CourseOffering co ON co.offering_id=sc.offering_id
JOIN Course c ON c.Cno=co.Cno WHERE sc.enrollment_status IN ('在读','完成')
GROUP BY sc.Sno, c.Cno, c.Cname HAVING COUNT(DISTINCT co.term_code) > 1;

-- SQL-15 审计日志查询
SELECT log_id, actor_user_id, action_name, entity_name, record_key, created_at
FROM AuditLog ORDER BY created_at DESC, log_id DESC LIMIT 50;

-- SQL-16 新增测试学生，事务提交
SELECT COUNT(*) AS before_count FROM Student WHERE Sno='0000000000016' AND email='sql16.student@example.invalid';
START TRANSACTION;
INSERT INTO Student (Sno, Sname, Ssex, birth_date, dept_id, email)
VALUES ('0000000000016', 'SQL测试学生', '未说明', CURRENT_DATE - INTERVAL 20 YEAR, (SELECT dept_id FROM Department WHERE dept_code='CS'), 'sql16.student@example.invalid');
SELECT Sno, Sname FROM Student WHERE Sno='0000000000016' AND email='sql16.student@example.invalid';
COMMIT;
SELECT Sno, Sname, student_status FROM Student WHERE Sno='0000000000016' AND email='sql16.student@example.invalid';

-- SQL-17 修改测试学生状态，事务提交
SELECT Sno, student_status FROM Student WHERE Sno='0000000000016' AND email='sql16.student@example.invalid';
START TRANSACTION;
UPDATE Student SET student_status='休学' WHERE Sno='0000000000016' AND email='sql16.student@example.invalid';
SELECT Sno, student_status FROM Student WHERE Sno='0000000000016' AND email='sql16.student@example.invalid';
COMMIT;

-- SQL-18 新增测试教师，事务提交
START TRANSACTION;
INSERT INTO Teacher (teacher_no, teacher_name, dept_id, email)
VALUES ('TTEST01', 'SQL测试教师', (SELECT dept_id FROM Department WHERE dept_code='CS'), 'sqltest.teacher@example.edu.cn');
SELECT teacher_no, teacher_name FROM Teacher WHERE teacher_no='TTEST01';
COMMIT;

-- SQL-19 新增测试课程，事务提交
START TRANSACTION;
INSERT INTO Course (Cno, Cname, Ccredit, total_hours, dept_id)
VALUES ('CT01', 'SQL测试课程', 2.0, 32, (SELECT dept_id FROM Department WHERE dept_code='CS'));
SELECT Cno, Cname, Ccredit FROM Course WHERE Cno='CT01';
COMMIT;

-- SQL-20 修改测试课程学分并核对
START TRANSACTION;
UPDATE Course SET Ccredit=3.0 WHERE Cno='CT01' AND course_status='启用';
SELECT Cno, Ccredit FROM Course WHERE Cno='CT01';
COMMIT;

-- SQL-21 新增测试学期
START TRANSACTION;
INSERT INTO Term (term_code, term_name, start_date, end_date, selection_start, selection_end, term_status)
VALUES ('TEST-TERM', 'SQL测试学期', '2028-02-01', '2028-07-01', '2028-01-01 08:00:00', '2028-02-10 23:59:59', '未开始');
SELECT term_code, term_name FROM Term WHERE term_code='TEST-TERM';
COMMIT;

-- SQL-22 新增测试教学班并绑定教师
START TRANSACTION;
INSERT INTO CourseOffering (term_code, Cno, section_code, capacity, offering_status)
VALUES ('TEST-TERM', 'CT01', 'A', 30, '草稿');
SET @test_offering = LAST_INSERT_ID();
INSERT INTO OfferingTeacher (offering_id, teacher_no, is_primary) VALUES (@test_offering, 'TTEST01', 1);
SELECT co.offering_id, co.term_code, co.Cno, ot.teacher_no FROM CourseOffering co JOIN OfferingTeacher ot ON ot.offering_id=co.offering_id WHERE co.offering_id=@test_offering;
COMMIT;

-- SQL-23 新增测试排课
START TRANSACTION;
SET @test_offering = (SELECT offering_id FROM CourseOffering WHERE term_code='TEST-TERM' AND Cno='CT01' AND section_code='A');
INSERT INTO OfferingSchedule (offering_id, weekday, start_period, end_period, room)
VALUES (@test_offering, 6, 3, 4, 'TEST-ROOM');
SELECT offering_id, weekday, start_period, end_period, room FROM OfferingSchedule WHERE offering_id=@test_offering;
COMMIT;

-- SQL-24 事务选课：先锁学生-学期行，再锁教学班行，条件满足才插入
START TRANSACTION;
INSERT INTO StudentTermGuard (Sno, term_code)
VALUES ('2024001008', '2026-FALL')
ON DUPLICATE KEY UPDATE version_no = version_no;
SELECT Sno, term_code FROM StudentTermGuard WHERE Sno='2024001008' AND term_code='2026-FALL' FOR UPDATE;
SELECT offering_id, capacity FROM CourseOffering WHERE offering_id=(SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C001' AND section_code='B') FOR UPDATE;
INSERT INTO SC (Sno, offering_id, enrollment_status)
SELECT '2024001008', co.offering_id, '在读'
FROM CourseOffering co
WHERE co.term_code='2026-FALL' AND co.Cno='C001' AND co.section_code='B' AND co.offering_status='开放'
  AND (SELECT COUNT(*) FROM SC x WHERE x.offering_id=co.offering_id AND x.enrollment_status IN ('在读','完成')) < co.capacity
  AND NOT EXISTS (SELECT 1 FROM SC x WHERE x.Sno='2024001008' AND x.offering_id=co.offering_id);
SELECT ROW_COUNT() AS inserted_rows;
ROLLBACK;

-- SQL-25 更新一条草稿成绩并记录版本
START TRANSACTION;
UPDATE SC SET score=60.00, grade_status='草稿', grade_version=grade_version+1
WHERE Sno='2024001004' AND offering_id=(SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C001' AND section_code='B') AND grade_status='草稿';
SELECT Sno, score, grade_status, grade_version FROM SC WHERE Sno='2024001004' AND offering_id=(SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C001' AND section_code='B');
ROLLBACK;

-- SQL-26 退选采用状态变化，保留选课记录与事件历史
START TRANSACTION;
UPDATE SC SET enrollment_status='退选', dropped_at=CURRENT_TIMESTAMP(3)
WHERE Sno='2024001008' AND offering_id=(SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C005' AND section_code='A') AND enrollment_status='在读';
INSERT INTO EnrollmentEvent (Sno, offering_id, event_type, operator_name, reason)
SELECT '2024001008', offering_id, '退选', 'SQL演示', '事务演示，回滚保留固定种子'
FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C005' AND section_code='A';
SELECT Sno, enrollment_status, dropped_at FROM SC WHERE Sno='2024001008' AND offering_id=(SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C005' AND section_code='A');
ROLLBACK;

-- SQL-27 删除无引用的测试数据，事务提交
START TRANSACTION;
SELECT Sno, Sname, student_status FROM Student WHERE Sno='0000000000016' AND email='sql16.student@example.invalid';
DELETE FROM Student WHERE Sno='0000000000016' AND email='sql16.student@example.invalid';
SELECT ROW_COUNT() AS deleted_rows;
COMMIT;
SELECT COUNT(*) AS remaining_rows FROM Student WHERE Sno='0000000000016' AND email='sql16.student@example.invalid';

-- SQL-28 重复主键/唯一约束反例，预期被拒绝且已有行不变
INSERT INTO Course (Cno, Cname, Ccredit, total_hours, dept_id)
VALUES ('C001', '重复课程测试', 2.0, 32, (SELECT dept_id FROM Department WHERE dept_code='CS'));
SELECT Cno, Cname FROM Course WHERE Cno='C001';

-- SQL-29 外键与 CHECK 约束反例，分别执行并保存真实错误文本
INSERT INTO SC (Sno, offering_id, enrollment_status) VALUES ('NO_SUCH_STUDENT', 1, '在读');
INSERT INTO CourseOffering (term_code, Cno, section_code, capacity, offering_status) VALUES ('2026-FALL', 'C001', 'Z', 0, '开放');

-- SQL-30 事务回滚前后核对，预期计数相同
SET @before_count = (SELECT COUNT(*) FROM SC);
START TRANSACTION;
INSERT INTO SC (Sno, offering_id, enrollment_status)
VALUES ('2024001008', (SELECT offering_id FROM CourseOffering WHERE term_code='2026-FALL' AND Cno='C001' AND section_code='B'), '在读');
SET @during_count = (SELECT COUNT(*) FROM SC);
ROLLBACK;
SET @after_count = (SELECT COUNT(*) FROM SC);
SELECT @before_count AS before_count, @during_count AS during_count, @after_count AS after_count,
       IF(@before_count=@after_count, 'PASS', 'FAIL') AS rollback_check;
