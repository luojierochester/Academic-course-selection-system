function archiveTable(caption, headings, rows) {
  return `<div class="table-wrap archive-table" tabindex="0" role="region" aria-label="${caption}">
    <table><caption class="sr-only">${caption}</caption>
    <thead><tr>${headings.map((title) => `<th scope="col">${title}</th>`).join('')}</tr></thead>
    <tbody>${rows.join('')}</tbody></table></div>`;
}

function mountArchive(panel) {
  const archive = document.createElement('section');
  archive.className = 'panel archive-panel';
  panel.replaceChildren(archive);
  return archive;
}

function empty(text) {
  return `<p class="empty-state">${text}</p>`;
}

function showLoadError(holder, error, retry) {
  holder.replaceChildren();
  const line = document.createElement('div');
  line.className = 'archive-error';
  const message = document.createElement('p');
  message.setAttribute('role', 'alert');
  message.textContent = error.message;
  const button = document.createElement('button');
  button.type = 'button';
  button.className = 'ghost-button';
  button.textContent = '重新加载';
  button.addEventListener('click', retry);
  line.append(message, button);
  holder.append(line);
}

function formDialog(archive, { title, fields, submitText, configure, save, afterSave }) {
  const dialog = document.createElement('dialog');
  dialog.className = 'archive-dialog';
  dialog.setAttribute('aria-labelledby', 'recordDialogTitle');
  dialog.innerHTML = `<form>
    <h2 id="recordDialogTitle">${title}</h2>
    ${fields}
    <p class="form-message error" data-error role="alert" hidden></p>
    <div class="dialog-actions"><button type="button" class="ghost-button" data-cancel>取消</button>
    <button type="submit" class="small-button">${submitText}</button></div>
  </form>`;
  archive.append(dialog);
  const form = dialog.querySelector('form');
  const submit = form.querySelector('[type=submit]');
  const cancel = form.querySelector('[data-cancel]');
  const message = form.querySelector('[data-error]');
  cancel.addEventListener('click', () => dialog.close());
  dialog.addEventListener('close', () => dialog.remove(), { once: true });
  dialog.addEventListener('cancel', (event) => { if (submit.disabled && cancel.disabled) event.preventDefault(); });
  configure?.(form);
  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    if (submit.disabled) return;
    submit.disabled = true;
    cancel.disabled = true;
    message.hidden = true;
    form.setAttribute('aria-busy', 'true');
    try {
      await save(form);
    } catch (error) {
      message.textContent = error.message;
      message.hidden = false;
      submit.disabled = !!error.requiresReload;
      return;
    } finally {
      form.removeAttribute('aria-busy');
      cancel.disabled = false;
    }
    dialog.close();
    if (archive.isConnected) await afterSave?.();
  });
  dialog.showModal();
}

function searchBar(label, placeholder, term, escape) {
  return `<form class="archive-search" role="search"><label>${label}
    <input type="search" name="keyword" maxlength="80" placeholder="${placeholder}" value="${escape(term)}"></label>
    <button class="ghost-button" type="submit">查询</button></form>`;
}

function onSearch(archive, load) {
  archive.querySelector('form[role=search]').addEventListener('submit', (event) => {
    event.preventDefault();
    load(event.currentTarget.elements.keyword.value.trim());
  });
}

function ageFromDate(isoDate, today) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(isoDate)) return '';
  const yearDifference = Number(today.slice(0, 4)) - Number(isoDate.slice(0, 4));
  return yearDifference - Number(today.slice(5) < isoDate.slice(5));
}

function fieldHint(input, invalid, message) {
  input.setCustomValidity(invalid ? message : '');
}

function studentForm(archive, services, departments, current, afterSave, today) {
  const { api, escapeHtml: esc, toast } = services;
  const isEdit = !!current;
  const hasBirthDate = !!current?.birth_date;
  const sno = current?.Sno || '';
  const departmentOptions = departments.map((dept) => `<option value="${esc(dept.dept_id)}"
    ${String(dept.dept_id) === String(current?.dept_id) ? 'selected' : ''}>${esc(dept.dept_id)} · ${esc(dept.dept_name)}</option>`);
  // An archived department may still be linked to an older student.
  if (current?.dept_id && !departments.some((dept) => String(dept.dept_id) === String(current.dept_id))) {
    departmentOptions.unshift(`<option value="${esc(current.dept_id)}" selected disabled>${esc(current.dept_id)} · ${esc(current.dept_name)}（停用）</option>`);
  }
  const sexes = ['未说明', '男', '女', '其他'].map((value) => `<option ${value === current?.Ssex ? 'selected' : ''}>${value}</option>`).join('');
  formDialog(archive, {
    title: isEdit ? '修改学生档案' : '新增学生',
    submitText: isEdit ? '保存修改' : '新增学生',
    fields: `<div class="record-fields">
      <label>学号<input name="Sno" inputmode="numeric" pattern="[0-9]{8,13}" title="请输入 8 至 13 位数字" placeholder="8 至 13 位数字"
        value="${esc(sno)}" ${isEdit ? 'readonly' : 'autofocus'} required></label>
      <label>姓名<input name="Sname" maxlength="50" value="${esc(current?.Sname)}" ${isEdit ? 'autofocus' : ''} required></label>
      <label>性别<select name="Ssex">${sexes}</select></label>
      <label>年龄（岁）<input name="age" type="number" inputmode="numeric" min="18" max="30" step="1" placeholder="18 至 30"
        value="${esc(current?.age)}" ${hasBirthDate ? 'readonly' : ''} required></label>
      ${hasBirthDate ? `<label class="full-field">出生日期<input name="birthDate" type="date" required value="${esc(current.birth_date)}" aria-describedby="birthHint">
        <small id="birthHint">年龄按出生日期计算。</small></label>` : ''}
      <label class="full-field">院系编号及名称<select name="deptId" required><option value="">请选择院系</option>${departmentOptions.join('')}</select></label>
      ${current?.class_id ? '<p class="field-note full-field" data-transfer hidden>更换院系后，原行政班关联将解除。</p>' : ''}
    </div>`,
    configure(form) {
      const { Sno, age, birthDate, deptId, Sname } = form.elements;
      function validate() {
        fieldHint(Sno, !/^[0-9]{8,13}$/.test(Sno.value), '输入不符合要求，学号须为 8 至 13 位数字。');
        fieldHint(Sname, !Sname.value.trim(), '请输入学生姓名。');
        if (birthDate) age.value = ageFromDate(birthDate.value, today);
        const validAge = /^\d+$/.test(age.value) && Number(age.value) >= 18 && Number(age.value) <= 30;
        fieldHint(birthDate || age, !validAge, '输入不符合要求，年龄须为 18 至 30 周岁。');
        const transfer = form.querySelector('[data-transfer]');
        if (transfer) transfer.hidden = String(current.dept_id) === deptId.value;
      }
      form.addEventListener('input', validate);
      form.addEventListener('change', validate);
      validate();
    },
    async save(form) {
      const values = form.elements;
      const name = values.Sname.value.trim();
      const age = Number(values.age.value);
      const payload = {};
      if (!isEdit) payload.Sno = values.Sno.value;
      if (!isEdit || name !== current.Sname) payload.Sname = name;
      if (!isEdit || values.Ssex.value !== current.Ssex) payload.Ssex = values.Ssex.value;
      if (!isEdit || age !== current.age) payload.age = age;
      if (!isEdit || String(current.dept_id) !== values.deptId.value) payload.deptId = Number(values.deptId.value);
      if (hasBirthDate && values.birthDate.value !== current.birth_date) payload.birthDate = values.birthDate.value;
      if (!Object.keys(payload).length) return;
      await api(isEdit ? `/admin/students/${encodeURIComponent(sno)}` : '/admin/students', {
        method: isEdit ? 'PATCH' : 'POST', body: JSON.stringify(payload)
      });
      toast(isEdit ? '学生档案已更新' : '学生档案已新增');
    },
    afterSave
  });
}

export async function showStudentArchive(panel, services) {
  const { api, escapeHtml: esc, labelStatus, toast, user } = services;
  const archive = mountArchive(panel);
  let sequence = 0;
  async function load(keyword = '', focusSearch = false) {
    const request = ++sequence;
    archive.innerHTML = `<div class="archive-toolbar">${searchBar('查询学生', '学号或姓名', keyword, esc)}
      <button class="small-button" type="button" data-new disabled>新增学生</button></div>
      <div data-list aria-live="polite">${empty('正在加载学生档案…')}</div>`;
    onSearch(archive, (term) => load(term, true));
    const holder = archive.querySelector('[data-list]');
    try {
      const data = await api(`/admin/students?keyword=${encodeURIComponent(keyword)}`);
      if (!archive.isConnected || request !== sequence) return;
      const { students, departments } = data;
      const today = data.asOfDate || new Intl.DateTimeFormat('sv-SE', { timeZone: 'Asia/Shanghai' }).format(new Date());
      const open = (student) => studentForm(archive, services, departments, student, () => load(keyword), today);
      const add = archive.querySelector('[data-new]');
      add.disabled = !departments.length;
      add.addEventListener('click', () => open(null));
      const canDelete = ['校级教务', '系统运维'].includes(user.role);
      holder.innerHTML = (departments.length ? '' : '<p class="field-note">当前没有可选院系。</p>') + (students.length ? archiveTable(
        '学生档案', ['学号', '姓名', '性别', '年龄（岁）', '状态', '院系编号', '院系名称', '操作'],
        students.map((row, index) => `<tr><td class="tabular">${esc(row.Sno)}</td><td><b>${esc(row.Sname)}</b></td><td>${esc(row.Ssex)}</td>
          <td class="tabular">${esc(row.age ?? '待补录')}</td><td>${labelStatus(row.student_status)}</td><td class="tabular">${esc(row.dept_id)}</td>
          <td>${esc(row.dept_name)}</td><td><div class="row-actions"><button type="button" class="table-action" data-edit="${index}" aria-label="修改 ${esc(row.Sname)} 的学生档案">修改</button>
          ${canDelete ? `<button type="button" class="table-action danger" data-delete="${index}" aria-label="删除 ${esc(row.Sname)} 的学生档案">删除</button>` : ''}</div></td></tr>`)
      ) : empty(keyword ? '没有找到匹配的学生，请核对学号或姓名。' : '暂无学生档案。'));
      holder.querySelectorAll('[data-edit]').forEach((button) => button.addEventListener('click', () => open(students[button.dataset.edit])));
      holder.querySelectorAll('[data-delete]').forEach((button) => button.addEventListener('click', async () => {
        const row = students[button.dataset.delete];
        if (!window.confirm(`确认删除 ${row.Sname}（${row.Sno}）的学生档案？`)) return;
        button.disabled = true;
        try {
          await api(`/admin/students/${encodeURIComponent(row.Sno)}`, { method: 'DELETE' });
          toast('学生档案已删除');
          if (archive.isConnected && request === sequence) await load(keyword);
        } catch (error) { toast(error.message, true); button.disabled = false; }
      }));
      if (focusSearch) archive.querySelector('[name=keyword]').focus();
    } catch (error) {
      if (holder.isConnected) showLoadError(holder, error, () => load(keyword));
    }
  }
  await load();
}

export async function showTeacherArchive(panel, services) {
  const { api, escapeHtml: esc, labelStatus, toast } = services;
  const archive = mountArchive(panel);
  if (services.user.role !== '校级教务') {
    archive.textContent = '当前账号无法访问教师档案。';
    return;
  }
  let keyword = '';
  function openPage(content, parents = []) {
    archive.innerHTML = '';
    if (parents.length) {
      const nav = document.createElement('nav');
      nav.className = 'archive-crumbs';
      nav.setAttribute('aria-label', '档案路径');
      for (const item of parents) {
        const button = document.createElement('button');
        button.className = 'text-button';
        button.textContent = item.label;
        button.addEventListener('click', item.open);
        nav.append(button);
      }
      archive.append(nav);
    }
    const section = document.createElement('div');
    section.innerHTML = content;
    archive.append(section);
    return section;
  }
  function focusHeading(section) {
    section.querySelector('h2')?.focus({ preventScroll: true });
  }
  async function list(term = keyword, focus = false) {
    keyword = term;
    const section = openPage(`<div class="archive-toolbar">${searchBar('查询教师', '教师工号或姓名', term, esc)}</div>
      <div data-list aria-live="polite">${empty('正在加载教师档案…')}</div>`);
    onSearch(section, (value) => list(value, true));
    const holder = section.querySelector('[data-list]');
    try {
      const { teachers } = await api(`/admin/teachers?keyword=${encodeURIComponent(term)}`);
      if (!section.isConnected) return;
      holder.innerHTML = teachers.length ? archiveTable('全校教师名录', ['工号', '教师姓名', '所属院系', '状态', '教学班数', '操作'],
        teachers.map((row, index) => `<tr><td class="tabular">${esc(row.teacher_no)}</td><td><b>${esc(row.teacher_name)}</b></td><td>${esc(row.dept_name || '未分配院系')}</td>
          <td>${labelStatus(row.teacher_status)}</td><td class="tabular">${esc(row.offering_count)}</td>
          <td><button class="table-action" data-courses="${index}" aria-label="查看 ${esc(row.teacher_name)} 的授课">查看授课</button></td></tr>`))
        : empty(term ? '没有找到匹配的教师，请核对工号或姓名。' : '暂无教师档案。');
      holder.querySelectorAll('[data-courses]').forEach((button) => button.addEventListener('click', () => courses(teachers[button.dataset.courses])));
      if (focus) section.querySelector('input').focus({ preventScroll: true });
    } catch (error) { if (section.isConnected) showLoadError(holder, error, () => list(term)); }
  }
  const directory = { label: '教师名录', open: () => list(keyword, true) };
  function teacherPath(teacher) {
    return `/admin/teachers/${encodeURIComponent(teacher.teacher_no)}/offerings`;
  }
  async function courses(teacher) {
    const section = openPage(`<div class="archive-heading"><h2 tabindex="-1">${esc(teacher.teacher_name)}的授课</h2>
      <p>工号 ${esc(teacher.teacher_no)} · ${esc(teacher.dept_name || '未分配院系')}</p></div>
      <div data-list aria-live="polite">${empty('正在加载教学班…')}</div>`, [directory]);
    focusHeading(section);
    const holder = section.querySelector('[data-list]');
    try {
      const { offerings } = await api(teacherPath(teacher));
      if (!section.isConnected) return;
      holder.innerHTML = offerings.length ? archiveTable('任课教学班', ['课程号', '课程名称', '学期', '教学班', '人数', '状态', '操作'],
        offerings.map((row, index) => `<tr><td>${esc(row.Cno)}</td><td><b>${esc(row.Cname)}</b></td><td>${esc(row.term_name || row.term_code)}</td><td>${esc(row.section_code)}</td>
          <td class="tabular">${esc(row.enrolled_count)}</td><td>${labelStatus(row.offering_status)}</td>
          <td><button class="table-action" data-class="${index}" aria-label="查看 ${esc(row.Cname)} ${esc(row.section_code)} 的学生名单">查看名单</button></td></tr>`))
        : empty('该教师暂无授课记录。');
      holder.querySelectorAll('[data-class]').forEach((button) => button.addEventListener('click', () => roster(teacher, offerings[button.dataset.class])));
    } catch (error) { if (section.isConnected) showLoadError(holder, error, () => courses(teacher)); }
  }
  async function roster(teacher, offering, focusStudent = '') {
    const path = `${teacherPath(teacher)}/${encodeURIComponent(offering.offering_id)}`;
    const section = openPage(`<div class="archive-heading"><h2 tabindex="-1">${esc(offering.Cname)} · 学生名单</h2>
      <p>${esc(teacher.teacher_name)} · ${esc(offering.term_name || offering.term_code)} · ${esc(offering.section_code)} 班</p></div>
      <div data-list aria-live="polite">${empty('正在加载选课名单…')}</div>`, [directory, { label: `${teacher.teacher_name}的授课`, open: () => courses(teacher) }]);
    focusHeading(section);
    const holder = section.querySelector('[data-list]');
    try {
      const { roster: students } = await api(`${path}/roster`);
      if (!section.isConnected) return;
      holder.innerHTML = students.length ? archiveTable('教学班学生及成绩', ['学号', '姓名', '选课状态', '成绩', '成绩状态', '操作'],
        students.map((row, index) => `<tr><td class="tabular">${esc(row.Sno)}</td><td><b>${esc(row.Sname)}</b></td><td>${labelStatus(row.enrollment_status)}</td>
          <td class="tabular">${esc(row.score ?? '—')}</td><td>${esc(row.grade_status || '未录入')}</td>
          <td>${['在读', '完成'].includes(row.enrollment_status) ? `<button class="table-action" data-grade="${index}" aria-label="修改 ${esc(row.Sname)} 的成绩">修改成绩</button>`
            : '<span class="muted-text">只读</span>'}</td></tr>`))
        : empty('该教学班暂无选课记录。');
      holder.querySelectorAll('[data-grade]').forEach((button) => {
        const student = students[button.dataset.grade];
        button.addEventListener('click', () => editGrade(path, teacher, offering, student));
        if (focusStudent === student.Sno) button.focus({ preventScroll: true });
      });
    } catch (error) { if (section.isConnected) showLoadError(holder, error, () => roster(teacher, offering)); }
  }
  function editGrade(path, teacher, offering, student) {
    const reload = () => roster(teacher, offering, student.Sno);
    formDialog(archive, {
      title: '修改学生成绩', submitText: '保存成绩',
      fields: `<dl class="grade-context"><dt>学生</dt><dd><b>${esc(student.Sname)}</b>（${esc(student.Sno)}）</dd>
        <dt>课程</dt><dd>${esc(offering.Cname)} · ${esc(offering.section_code)} 班</dd>
        <dt>原成绩</dt><dd>${esc(student.score ?? '尚未录入')}</dd></dl>
        <label>新成绩<input name="score" type="number" min="0" max="100" step="0.01" inputmode="decimal" autofocus required
          value="${esc(student.score)}" aria-describedby="scoreHint"><small id="scoreHint">0 至 100 分，可保留两位小数。</small></label>`,
      configure(form) {
        const input = form.elements.score;
        input.addEventListener('focus', () => input.select(), { once: true });
        input.addEventListener('input', () => {
          fieldHint(input, input.value === '' || input.validity.rangeUnderflow || input.validity.rangeOverflow || input.validity.stepMismatch,
            '输入不符合要求，成绩应为 0 至 100 分，最多保留两位小数。');
        });
      },
      async save(form) {
        try {
          await api(`${path}/grades/${encodeURIComponent(student.Sno)}`, {
            method: 'PATCH', body: JSON.stringify({ score: Number(form.elements.score.value), gradeVersion: student.grade_version })
          });
        } catch (error) {
          if (error.status === 409) {
            const dialog = form.closest('dialog');
            dialog.querySelector('[data-cancel]').textContent = '查看最新名单';
            dialog.addEventListener('close', () => { if (archive.isConnected) reload(); }, { once: true });
            error.requiresReload = true;
            error.message += '。请查看最新名单后再操作。';
          }
          throw error;
        }
        toast(`${student.Sname}的成绩已保存`);
      },
      afterSave: reload
    });
  }
  await list();
}
