import { showStudentArchive, showTeacherArchive } from './archives.js';

const state = { user: null, active: 'home', summary: null, teacher: null, audit: [] };

const $ = (selector) => document.querySelector(selector);
const escapeHtml = (value) => String(value ?? '').replace(/[&<>'"]/g, (char) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', "'": '&#39;', '"': '&quot;' }[char]));
const csrfToken = () => document.cookie.split('; ').find((part) => part.startsWith('edu_exp3_csrf='))?.split('=').slice(1).join('=') || '';

async function api(path, options = {}) {
  const method = (options.method || 'GET').toUpperCase();
  const headers = { 'Content-Type': 'application/json', ...options.headers };
  if (!['GET', 'HEAD', 'OPTIONS'].includes(method)) headers['X-CSRF-Token'] = csrfToken();
  const response = await fetch(`/api${path}`, { credentials: 'same-origin', ...options, headers });
  const body = response.status === 204 ? null : await response.json().catch(() => ({}));
  if (!response.ok) {
    const error = new Error(body.error || '请求失败');
    error.requestId = body.requestId;
    error.status = response.status;
    throw error;
  }
  if (body?.requestId) showRequest(body.requestId);
  return body;
}

function showRequest(id) {
  const badge = $('#requestBadge');
  if (!id || !badge) return;
  badge.textContent = `REQ ${id.slice(0, 12)}`;
  badge.hidden = false;
}

function toast(message, isError = false) {
  const node = $('#toast');
  node.textContent = message;
  node.classList.toggle('error-toast', isError);
  node.hidden = false;
  window.clearTimeout(toast.timer);
  toast.timer = window.setTimeout(() => { node.hidden = true; }, 3600);
}

function labelStatus(value) {
  const safe = escapeHtml(value || '—');
  const tone = value === '开放' || value === '在读' || value === '已完成' ? '' : value === '已选' ? 'warn' : 'muted';
  return `<span class="pill ${tone}">${safe}</span>`;
}

function roleLabel(role) { return ({ 学生: '学生端', 教师: '教师端', 院系教务: '院系教务', 校级教务: '校级教务', 系统运维: '系统运维' }[role] || role); }

function setView(loggedIn) {
  $('#loginView').hidden = loggedIn;
  $('#appView').hidden = !loggedIn;
}

function navItems() {
  const role = state.user.role;
  const items = [{ id: 'home', icon: '⌂', label: '总览' }];
  if (role === '学生') items.push({ id: 'student', icon: '▣', label: '选课与成绩' });
  if (role === '教师') items.push({ id: 'teacher', icon: '◒', label: '教学班管理' });
  if (['院系教务', '校级教务', '系统运维'].includes(role)) items.push({ id: 'academic', icon: '▤', label: '学生档案' });
  if (role === '校级教务') items.push({ id: 'faculty', icon: '▥', label: '教师档案' });
  if (['校级教务', '系统运维'].includes(role)) items.push({ id: 'audit', icon: '◌', label: '审计日志' });
  return items;
}

function renderNav() {
  $('#navList').innerHTML = navItems().map((item) => {
    const active = state.active === item.id;
    return `<button class="nav-button ${active ? 'active' : ''}" data-nav="${item.id}" aria-label="${item.label}" title="${item.label}" aria-current="${active ? 'page' : 'false'}"><span class="nav-icon" aria-hidden="true">${item.icon}</span><span>${item.label}</span></button>`;
  }).join('');
  $('#navList').querySelectorAll('[data-nav]').forEach((button) => button.addEventListener('click', () => {
    state.active = button.dataset.nav;
    renderWorkspace();
  }));
}
function resetPanels() { ['studentPanel', 'teacherPanel', 'academicPanel', 'auditPanel'].forEach((id) => { const node = $(`#${id}`); node.hidden = true; node.innerHTML = ''; }); }

function renderHeader(title, subtitle) {
  $('#roleEyebrow').textContent = roleLabel(state.user.role);
  $('#pageTitle').textContent = title;
  $('#pageSubtitle').textContent = subtitle;
}

function renderHome() {
  const panel = $('#studentPanel');
  panel.hidden = false;
  renderHeader('欢迎回来', `${state.user.username}，这是你的教务工作台。`);
  panel.innerHTML = `<div class="panel"><div class="panel-header"><div><h2>当前账号</h2><p>已按角色加载可访问的业务模块。</p></div>${labelStatus('已登录')}</div><div class="metric-grid"><div class="metric"><div class="metric-label">角色</div><div class="metric-value">${escapeHtml(roleLabel(state.user.role))}</div></div><div class="metric"><div class="metric-label">身份标识</div><div class="metric-value">${escapeHtml(state.user.studentNo || state.user.teacherNo || '教务')}</div></div><div class="metric"><div class="metric-label">数据范围</div><div class="metric-value">按权限隔离</div></div></div></div><div class="panel"><div class="panel-header"><div><h2>开始操作</h2><p>从左侧选择业务模块，系统会返回可追踪的请求编号。</p></div></div><div class="empty-state">${navItems().length > 1 ? '请选择左侧功能进入业务页面。' : '当前账号没有可展示的业务模块。'}</div></div>`;
}

async function loadStudent() {
  const panel = $('#studentPanel');
  panel.hidden = false;
  renderHeader('选课与成绩', '查看可选教学班、个人成绩与选课状态。');
  panel.innerHTML = '<div class="panel"><div class="empty-state">正在加载学生数据…</div></div>';
  try { state.summary = await api('/student/summary'); renderStudent(); } catch (error) { panel.innerHTML = `<div class="panel"><div class="empty-state error">${escapeHtml(error.message)}</div></div>`; }
}

function renderStudent() {
  const panel = $('#studentPanel');
  const summary = state.summary || { student: {}, transcript: [], offerings: [] };
  const student = summary.student || {};
  const transcript = summary.transcript || [];
  const offerings = summary.offerings || [];
  panel.innerHTML = `<div class="panel"><div class="panel-header"><div><h2>${escapeHtml(student.Sname || state.user.username)}</h2><p>${escapeHtml(student.Sno || state.user.studentNo || '')} · ${escapeHtml(student.age == null ? '年龄待补录' : `${student.age} 岁`)} · ${escapeHtml(student.email || '未设置邮箱')}</p></div>${labelStatus(student.student_status || '在读')}</div><div class="metric-grid"><div class="metric"><div class="metric-label">开放教学班</div><div class="metric-value">${offerings.length}</div></div><div class="metric"><div class="metric-label">成绩记录</div><div class="metric-value">${transcript.length}</div></div><div class="metric"><div class="metric-label">院系</div><div class="metric-value">${escapeHtml(student.dept_name || student.dept_id || '—')}</div></div></div></div>
  <div class="panel"><div class="panel-header"><div><h2>开放教学班</h2><p>窗口关闭时保留课程信息供查询，选退操作由数据库严格规则拦截。</p></div></div>${offerings.length ? `<div class="table-wrap"><table><thead><tr><th>课程</th><th>学期</th><th>班号</th><th>余量</th><th>状态</th><th>操作</th></tr></thead><tbody>${offerings.map((row) => { const enrolled = row.student_enrollment_status === '在读'; const completed = row.student_enrollment_status === '完成'; const selectionOpen = Number(row.selection_open) === 1; const action = completed ? '<span class="muted-text">已完成</span>' : !selectionOpen ? '<span class="muted-text">选课窗口已关闭</span>' : enrolled ? `<button class="table-action danger" data-drop="${row.offering_id}">提交退选</button>` : `<button class="table-action" data-enroll="${row.offering_id}">提交选课</button>`; return `<tr><td><b>${escapeHtml(row.Cno)}</b> ${escapeHtml(row.Cname)}</td><td>${escapeHtml(row.term_code)}</td><td>${escapeHtml(row.section_code)}</td><td>${escapeHtml(row.seats_left)}</td><td>${labelStatus(row.student_enrollment_status || row.offering_status)}</td><td>${action}</td></tr>`; }).join('')}</tbody></table></div>` : '<div class="empty-state">暂无开放教学班。</div>'}</div>
  <div class="panel"><div class="panel-header"><div><h2>我的成绩</h2><p>成绩由任课教师发布后进入个人成绩单。</p></div></div>${transcript.length ? `<div class="table-wrap"><table><thead><tr><th>课程</th><th>学期</th><th>学分</th><th>成绩</th><th>状态</th></tr></thead><tbody>${transcript.map((row) => `<tr><td><b>${escapeHtml(row.Cno)}</b> ${escapeHtml(row.Cname)}</td><td>${escapeHtml(row.term_name || row.term_code)}</td><td>${escapeHtml(row.Ccredit)}</td><td>${escapeHtml(row.score ?? '—')}</td><td>${labelStatus(row.grade_status)}</td></tr>`).join('')}</tbody></table></div>` : '<div class="empty-state">暂无成绩记录。</div>'}</div>`;
  panel.querySelectorAll('[data-enroll]').forEach((button) => button.addEventListener('click', async () => {
    button.disabled = true;
    try { await api('/student/enroll', { method: 'POST', body: JSON.stringify({ offeringId: Number(button.dataset.enroll) }) }); toast('选课申请已提交'); await loadStudent(); } catch (error) { toast(error.message, true); button.disabled = false; }
  }));
  panel.querySelectorAll('[data-drop]').forEach((button) => button.addEventListener('click', async () => {
    if (!window.confirm('确认退选该教学班？')) return;
    button.disabled = true;
    try { await api('/student/drop', { method: 'POST', body: JSON.stringify({ offeringId: Number(button.dataset.drop) }) }); toast('退选申请已提交'); await loadStudent(); } catch (error) { toast(error.message, true); button.disabled = false; }
  }));
}

async function loadTeacher() {
  const panel = $('#teacherPanel'); panel.hidden = false; renderHeader('教学班管理', '查看本人负责的教学班并发布成绩。'); panel.innerHTML = '<div class="panel"><div class="empty-state">正在加载教学班…</div></div>';
  try { state.teacher = await api('/teacher/offerings'); renderTeacher(); } catch (error) { panel.innerHTML = `<div class="panel"><div class="empty-state error">${escapeHtml(error.message)}</div></div>`; }
}

function renderTeacher() {
  const panel = $('#teacherPanel'); const offerings = state.teacher?.offerings || [];
  panel.innerHTML = `<div class="panel"><div class="panel-header"><div><h2>我的教学班</h2><p>仅显示当前教师被分配的教学班。</p></div></div>${offerings.length ? `<div class="table-wrap"><table><thead><tr><th>课程</th><th>学期</th><th>班号</th><th>人数</th><th>状态</th><th>操作</th></tr></thead><tbody>${offerings.map((row) => `<tr><td><b>${escapeHtml(row.Cno)}</b> ${escapeHtml(row.Cname)}</td><td>${escapeHtml(row.term_code)}</td><td>${escapeHtml(row.section_code)}</td><td>${escapeHtml(row.enrolled_count)} / ${escapeHtml(row.capacity)}</td><td>${labelStatus(row.offering_status)}</td><td><button class="table-action" data-roster="${row.offering_id}">查看花名册</button></td></tr>`).join('')}</tbody></table></div>` : '<div class="empty-state">暂无教学班。</div>'}</div><div id="rosterPanel"></div>`;
  panel.querySelectorAll('[data-roster]').forEach((button) => button.addEventListener('click', () => loadRoster(button.dataset.roster)));
}

async function loadRoster(offeringId) {
  const holder = $('#rosterPanel'); holder.innerHTML = '<div class="panel"><div class="empty-state">正在加载花名册…</div></div>';
  try { const data = await api(`/teacher/offerings/${offeringId}/roster`); holder.innerHTML = `<div class="panel"><div class="panel-header"><div><h2>选课名单</h2><p>成绩发布前请核对学生身份。</p></div></div>${data.roster.length ? `<div class="table-wrap"><table><thead><tr><th>学号</th><th>姓名</th><th>选课状态</th><th>成绩</th><th>发布成绩</th></tr></thead><tbody>${data.roster.map((row) => `<tr><td>${escapeHtml(row.Sno)}</td><td>${escapeHtml(row.Sname)}</td><td>${labelStatus(row.enrollment_status)}</td><td>${escapeHtml(row.score ?? '—')}</td><td><form class="confirm-row" data-grade-form><input aria-label="成绩" name="score" type="number" min="0" max="100" step="0.01" value="${escapeHtml(row.score ?? '')}" required><button class="table-action" type="submit">发布</button><input type="hidden" name="Sno" value="${escapeHtml(row.Sno)}"><input type="hidden" name="offeringId" value="${escapeHtml(offeringId)}"></form></td></tr>`).join('')}</tbody></table></div>` : '<div class="empty-state">暂无选课学生。</div>'}</div>`; holder.querySelectorAll('[data-grade-form]').forEach((form) => form.addEventListener('submit', submitGrade)); } catch (error) { holder.innerHTML = `<div class="panel"><div class="empty-state error">${escapeHtml(error.message)}</div></div>`; }
}

async function submitGrade(event) {
  event.preventDefault(); const form = event.currentTarget; const formData = new FormData(form); const button = form.querySelector('button'); button.disabled = true;
  try { await api('/teacher/grade', { method: 'POST', body: JSON.stringify({ Sno: formData.get('Sno'), offeringId: Number(formData.get('offeringId')), score: Number(formData.get('score')) }) }); toast('成绩已发布'); await loadRoster(formData.get('offeringId')); } catch (error) { toast(error.message, true); button.disabled = false; }
}

function loadArchive(mode) {
  const panel = $('#academicPanel');
  panel.hidden = false;
  const services = { api, escapeHtml, labelStatus, toast, user: state.user };
  if (mode === 'faculty') {
    renderHeader('教师档案', '按任课教师查看教学班、选课名单和学生成绩。');
    return showTeacherArchive(panel, services);
  }
  renderHeader('学生档案', '查询学籍资料，维护学生年龄与所属院系。');
  return showStudentArchive(panel, services);
}

async function loadAudit() { const panel = $('#auditPanel'); panel.hidden = false; renderHeader('审计日志', '查看最近的关键业务操作和请求链路。'); panel.innerHTML = '<div class="panel"><div class="empty-state">正在加载审计日志…</div></div>'; try { const data = await api('/audit/recent'); state.audit = data.logs || []; panel.innerHTML = `<div class="panel"><div class="panel-header"><div><h2>最近操作</h2><p>日志由数据库审计链记录，按时间倒序展示。</p></div></div>${state.audit.length ? `<div class="table-wrap"><table><thead><tr><th>时间</th><th>动作</th><th>对象</th><th>记录</th><th>请求</th></tr></thead><tbody>${state.audit.map((row) => `<tr><td>${escapeHtml(row.created_at)}</td><td>${escapeHtml(row.action_name)}</td><td>${escapeHtml(row.entity_name)}</td><td>${escapeHtml(row.record_key)}</td><td><code>${escapeHtml(row.request_id || '—')}</code></td></tr>`).join('')}</tbody></table></div>` : '<div class="empty-state">暂无审计记录。</div>'}</div>`; } catch (error) { panel.innerHTML = `<div class="panel"><div class="empty-state error">${escapeHtml(error.message)}</div></div>`; } }

async function renderWorkspace() {
  resetPanels();
  renderNav();
  if (state.active === 'home') return renderHome();
  if (state.active === 'student') return loadStudent();
  if (state.active === 'teacher') return loadTeacher();
  if (['academic', 'faculty'].includes(state.active)) return loadArchive(state.active);
  if (state.active === 'audit') return loadAudit();
}

async function completeLogin(user) {
  state.user = user;
  state.active = 'home';
  $('#currentUser').textContent = `${user.username} · ${roleLabel(user.role)}`;
  setView(true);
  await renderWorkspace();
  $('#mainContent').focus({ preventScroll: true });
}

async function checkSession() {
  try {
    const data = await api('/auth/me');
    await completeLogin(data.user);
  } catch {
    setView(false);
  }
}

const passwordToggle = $('#passwordToggle');
passwordToggle.addEventListener('click', () => {
  const password = $('#password');
  const visible = password.type === 'text';
  password.type = visible ? 'password' : 'text';
  passwordToggle.textContent = visible ? '显示' : '隐藏';
  passwordToggle.setAttribute('aria-label', visible ? '显示密码' : '隐藏密码');
  passwordToggle.setAttribute('aria-pressed', String(!visible));
});

$('#loginForm').addEventListener('submit', async (event) => {
  event.preventDefault();
  const errorNode = $('#loginError');
  const button = $('#loginButton');
  const buttonLabel = button.querySelector('span');
  errorNode.hidden = true;
  button.disabled = true;
  button.setAttribute('aria-busy', 'true');
  buttonLabel.textContent = '正在验证…';
  try {
    const data = await api('/auth/login', {
      method: 'POST',
      body: JSON.stringify({ username: $('#username').value.trim(), password: $('#password').value })
    });
    await completeLogin(data.user);
  } catch (error) {
    errorNode.textContent = error.message;
    errorNode.hidden = false;
    $('#username').focus();
  } finally {
    button.disabled = false;
    button.removeAttribute('aria-busy');
    buttonLabel.textContent = '进入系统';
  }
});

$('#logoutButton').addEventListener('click', async () => {
  try {
    await api('/auth/logout', { method: 'POST' });
  } finally {
    state.user = null;
    setView(false);
    $('#password').value = '';
    $('#username').focus();
  }
});checkSession();
