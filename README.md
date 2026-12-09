# 学生教务管理系统

面向高校的选课与成绩管理应用。浏览器端使用原生 HTML、CSS 和 JavaScript，服务端使用 Node.js、Express 和 MySQL。

- **学生**可以查看教学班及名额，在开放时段选课或退课，并查询已发布的成绩。
- **教师**可以查看自己所授教学班的学生名单并发布成绩。
- **校级教务**可以维护学生档案、查看教师授课情况、更正成绩和查看审计日志。

选课记录关联具体教学班。选课事务检查剩余名额和排课冲突，成绩更正使用版本号避免覆盖其他人的修改。

## 目录

| 目录 | 内容 |
| --- | --- |
| [public/](public/) | 页面、样式和前端交互 |
| [src/](src/) | API、鉴权、业务逻辑和数据库连接 |
| [database/](database/) | 建表、模拟数据、存储过程和权限 |
| [scripts/](scripts/) | 本地演示账号初始化 |

## 本地运行

1. 准备 Node.js 24 和 MySQL。在仓库根目录启动 MySQL 客户端，用有建库和授权权限的账号，在全新的实验库中按顺序执行以下文件。建库脚本会创建 `edu_exp3_lab`。

   ```sql
   SOURCE database/v1_01_schema_and_seed.sql
   SOURCE database/v1_07_enterprise_foundation.sql
   CREATE ROLE IF NOT EXISTS 'edu_exp3_app'@'%';
   SOURCE database/v1_17_selection_rules.sql
   SOURCE database/v1_18_grade_rules.sql
   SOURCE database/v1_13_application_role.sql
   SOURCE database/v1_19_student_profiles.sql
   SOURCE database/v1_20_admin_grades.sql
   ```

2. 创建专用数据库账号。将示例里的密码替换为自己生成的密码，再执行。

   ```sql
   CREATE USER 'edu_exp3_app_user'@'127.0.0.1' IDENTIFIED BY '<your-database-password>';
   GRANT 'edu_exp3_app'@'%' TO 'edu_exp3_app_user'@'127.0.0.1';
   SET DEFAULT ROLE 'edu_exp3_app'@'%' TO 'edu_exp3_app_user'@'127.0.0.1';
   ```

3. 在仓库根目录将 [`.env.example`](.env.example) 复制为 `.env`，填写数据库账号和密码。安装依赖后，在当前终端设置以下演示账号的密码环境变量，密码需含字母和数字且至少 12 位。

   | 角色 | 网页账号 | 密码环境变量 |
   | --- | --- | --- |
   | 学生 | `student.2024001001` | `DEMO_STUDENT_PASSWORD` |
   | 教师 | `teacher.T1001` | `DEMO_TEACHER_PASSWORD` |
   | 校级教务 | `academic_admin` | `DEMO_ACADEMIC_PASSWORD` |

   ```bash
   npm ci
   npm run bootstrap:accounts
   npm start
   ```

4. 打开 [http://127.0.0.1:3000](http://127.0.0.1:3000)。可用 `npm run check` 检查 JavaScript 语法，用 [`/api/health`](http://127.0.0.1:3000/api/health) 检查数据库连接。

[30 项 SQL 示例](database/examples/30-queries.sql)涵盖查询、增删改、约束和回滚。脚本含写入操作，演示时请先选中单独初始化的测试库。
