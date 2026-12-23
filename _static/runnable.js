// Редактируемые и запускаемые блоки кода прямо в книге.
// Python — Pyodide (CPython в браузере), SQL — PGlite (PostgreSQL в браузере).
// Движки грузятся с CDN при первом запуске; состояние общее в пределах страницы,
// как в ноутбуке: переменные Python и таблицы SQL живут до перезагрузки страницы.
// Для SQL-спринта подгружается демо-база из _static/sql-seeds/<id спринта>.sql.
(() => {
  const PYODIDE = "https://cdn.jsdelivr.net/pyodide/v0.29.5/full/";
  const PGLITE = "https://cdn.jsdelivr.net/npm/@electric-sql/pglite@0.5.17/dist/index.js";
  const BLOCKS = {
    python: "div.highlight-python, div.highlight-python3, div.highlight-ipython3",
    sql: "div.highlight-sql, div.highlight-postgresql",
  };
  const MAX_ROWS = 200;

  const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]);

  // ------------------------------------------------------------ Python
  const PY_HELPERS = `
import sys
def __show(obj):
    if obj is None:
        return None
    if hasattr(obj, "_repr_html_"):
        h = obj._repr_html_()
        if h:
            return ("html", h)
    return ("text", repr(obj))

def __figs():
    if "matplotlib.pyplot" not in sys.modules:
        return []
    import base64, io
    import matplotlib.pyplot as plt
    out = []
    for n in plt.get_fignums():
        buf = io.BytesIO()
        plt.figure(n).savefig(buf, format="png", bbox_inches="tight", dpi=100)
        out.append(base64.b64encode(buf.getvalue()).decode())
    plt.close("all")
    return out

async def __run(code):
    from pyodide.code import eval_code_async
    if "matplotlib" in code or "seaborn" in code:
        import matplotlib, warnings
        matplotlib.use("Agg")
        warnings.filterwarnings("ignore", message="FigureCanvasAgg is non-interactive")  # графики забирает __figs
    result = await eval_code_async(code, globals())
    return __show(result), __figs()
`;
  // Python работает в отдельном потоке: долгий расчёт не подвешивает страницу, и его можно прервать
  const PY_WORKER = `
importScripts(${JSON.stringify(PYODIDE + "pyodide.js")});
const ready = (async () => {
  const py = await loadPyodide({ indexURL: ${JSON.stringify(PYODIDE)} });
  py.runPython(${JSON.stringify(PY_HELPERS)});
  const line = (s) => postMessage({ line: s });
  py.setStdout({ batched: line });
  py.setStderr({ batched: line });
  return py;
})();
onmessage = async ({ data: { code, files } }) => {
  try {
    const py = await ready;
    for (const [name, text] of Object.entries(files || {})) py.FS.writeFile(name, text);
    postMessage({ status: "Загружаю пакеты…" });
    await py.loadPackagesFromImports(code, { messageCallback: () => {} });
    postMessage({ status: "Выполняю…" });
    const res = await py.globals.get("__run")(code);
    const [shown, figs] = res.toJs();
    res.destroy();
    postMessage({ done: true, shown, figs });
  } catch (e) {
    postMessage({ done: true, error: String(e.message || e) });
  }
};
`;
  const STOPPED = "Остановлено. Переменные сброшены: запустите нужные блоки выше заново.";
  let pyWorker = null, pyJob = null, pyQueue = Promise.resolve();

  // Файлы страницы: <script type="text/plain" class="py-data" data-file="имя.csv"> — шифруются вместе с HTML
  function pageFiles() {
    const files = {};
    document.querySelectorAll("script.py-data[data-file]").forEach((el) => (files[el.dataset.file] = el.textContent.trim() + "\n"));
    return files;
  }

  function stopPython() {
    if (!pyJob) return;
    pyWorker.terminate();
    pyWorker = null;
    pyJob.reject(new Error(STOPPED));
  }

  function execPython(code, onMessage) {
    return new Promise((resolve, reject) => {
      let files;
      if (!pyWorker) {
        pyWorker = new Worker(URL.createObjectURL(new Blob([PY_WORKER], { type: "text/javascript" })));
        files = pageFiles();
      }
      pyJob = { reject };
      pyWorker.onerror = (e) => {
        pyWorker.terminate();
        pyWorker = null;
        reject(new Error("Не удалось запустить Python: " + (e.message || "ошибка потока")));
      };
      pyWorker.onmessage = ({ data }) => (data.done ? resolve(data) : onMessage(data));
      pyWorker.postMessage({ code, files });
    }).finally(() => (pyJob = null));
  }

  function runPython(code, out, status) {
    const job = async () => {
      if (!pyWorker) status("Загружаю Python (≈10 МБ, только при первом запуске)…");
      const lines = [];
      const text = () => `<pre class="runnable-text">${esc(lines.join("\n"))}</pre>`;
      const { shown, figs = [], error } = await execPython(code, ({ line, status: s }) => {
        if (s) status(s);
        if (line !== undefined) {
          lines.push(line);
          out.innerHTML = text();
        }
      });
      let html = lines.length ? text() : "";
      if (error) {
        // Отрезаем служебные кадры Pyodide, оставляем трейсбек пользовательского кода
        const i = error.search(/File "<exec>", line \d+, in <module>/);
        html += `<pre class="runnable-error">${esc(i >= 0 ? "Traceback:\n  " + error.slice(i) : error)}</pre>`;
      } else {
        if (shown) {
          const [kind, value] = shown;
          html += kind === "html" ? `<div class="runnable-html">${value}</div>` : `<pre class="runnable-text">${esc(value)}</pre>`;
        }
        for (const png of figs) html += `<img class="runnable-fig" src="data:image/png;base64,${png}" alt="график">`;
      }
      out.innerHTML = html || '<span class="runnable-muted">Готово, вывода нет.</span>';
    };
    if (pyJob) status("Жду окончания предыдущего блока…");
    // Блоки выполняются по очереди, как ячейки ноутбука
    const result = pyQueue.then(job);
    pyQueue = result.catch(() => {});
    return result;
  }

  // ------------------------------------------------------------ SQL
  let pgReady;
  async function loadSeed() {
    const m = location.pathname.match(/\/m\d\d-[^/]+\/([^/]+)\/[^/]*$/);
    if (!m) return "";
    const root = document.documentElement.dataset.content_root || "";
    try {
      const r = await fetch(`${root}_static/sql-seeds/${m[1]}.sql`);
      return r.ok ? await r.text() : "";
    } catch {
      return "";
    }
  }
  function getPostgres(status) {
    return (pgReady ??= (async () => {
      status("Загружаю PostgreSQL (≈3 МБ, только при первом запуске)…");
      const { PGlite } = await import(PGLITE);
      const db = await PGlite.create();
      const seed = await loadSeed();
      if (seed) {
        status("Заполняю демо-базу…");
        await db.exec(seed);
      }
      return { db, seeded: Boolean(seed) };
    })());
  }

  // timestamp без таймзоны PGlite разбирает как локальное время: показываем в тех же часах, а не в UTC.
  // Тип столбца различает date (1082 — только дата) и timestamp/timestamptz (1114, 1184 — дата и время).
  function cell(v, type) {
    if (v === null || v === undefined) return '<span class="runnable-null">NULL</span>';
    if (v instanceof Date) {
      if (type === 1082) return esc(v.toISOString().slice(0, 10));
      const p = (n) => String(n).padStart(2, "0");
      const date = `${v.getFullYear()}-${p(v.getMonth() + 1)}-${p(v.getDate())}`;
      const midnight = v.getHours() + v.getMinutes() + v.getSeconds() === 0;
      return esc(midnight ? date : `${date} ${p(v.getHours())}:${p(v.getMinutes())}:${p(v.getSeconds())}`);
    }
    if (typeof v === "object") return esc(JSON.stringify(v));
    return esc(v);
  }

  async function runSql(code, out, status) {
    const { db, seeded } = await getPostgres(status);
    status("Выполняю…");
    try {
      const results = await db.exec(code);
      const last = [...results].reverse().find((r) => r.fields && r.fields.length);
      if (!last) {
        out.innerHTML = `<span class="runnable-muted">Готово. Выполнено запросов: ${results.length}.</span>`;
        return;
      }
      const names = last.fields.map((f) => f.name);
      const types = last.fields.map((f) => f.dataTypeID);
      const rows = last.rows.slice(0, MAX_ROWS);
      let html = '<div class="runnable-table"><table><thead><tr>' + names.map((n) => `<th>${esc(n)}</th>`).join("") + "</tr></thead><tbody>";
      for (const r of rows) html += "<tr>" + names.map((n, k) => `<td>${cell(r[n], types[k])}</td>`).join("") + "</tr>";
      html += "</tbody></table></div>";
      const more = last.rows.length > MAX_ROWS ? `, показаны первые ${MAX_ROWS}` : "";
      html += `<span class="runnable-muted">Строк: ${last.rows.length}${more}${seeded ? " · демо-данные, не данные курса" : ""}</span>`;
      out.innerHTML = html;
    } catch (e) {
      out.innerHTML = `<pre class="runnable-error">${esc(e.message || e)}</pre>`;
    }
  }

  // ------------------------------------------------------------ подсветка SQL при редактировании
  // CSS Custom Highlight API красит диапазоны текста, не трогая DOM: курсор, выделение и Ctrl+Z работают как обычно.
  // Цвета — как у Pygments на странице (::highlight в runnable.css). Без поддержки API остаётся подсветка Pygments.
  const HL = typeof CSS !== "undefined" && CSS.highlights && typeof Highlight === "function";
  const words = (s) => new Set(s.split(/\s+/));
  const SQL_KW = words(`select from where group by having order limit offset fetch as on join inner left right full outer
    cross natural using and or not is null in between like ilike similar exists case when then else end distinct all union
    intersect except with recursive insert into values update set delete create table view drop alter add column primary
    key foreign references default true false asc desc nulls first last filter over partition window rows range unbounded
    preceding following current row interval cast if replace temp temporary schema index unique check constraint
    returning lateral any some`);
  const SQL_TYPES = words(`int integer bigint smallint numeric decimal real float double precision text varchar char
    character varying boolean bool date time timestamp timestamptz serial bigserial json jsonb uuid`);
  // комментарий | строка | "имя" | число | слово (+ признак «дальше скобка» — функция) | оператор
  const SQL_TOKEN = /(--[^\n]*|\/\*[\s\S]*?(?:\*\/|$))|('(?:[^']|'')*'?)|("(?:[^"]|"")*"?)|(\b\d+(?:\.\d+)?(?:e[+-]?\d+)?\b)|([A-Za-zА-Яа-яЁё_][\wА-Яа-яЁё$]*)(?=(\s*\()?)|([<>=!|:+\-*/%^~]+)/gi;
  const hlRanges = new Map();   // pre → Map(класс → [Range])

  function highlightSql(pre) {
    // Enter в редактируемом блоке вставляет <br>, а не «\n»: считаем его переводом строки
    const nodes = [], starts = [];
    let text = "";
    const walker = document.createTreeWalker(pre, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT);
    for (let n; (n = walker.nextNode()); ) {
      if (n.nodeType === Node.TEXT_NODE) { nodes.push(n); starts.push(text.length); text += n.data; }
      else if (n.nodeName === "BR") { nodes.push(n); starts.push(text.length); text += "\n"; }
    }
    const at = (pos) => {   // позиция в тексте → [узел, смещение] для Range
      let i = starts.length - 1;
      while (i > 0 && starts[i] > pos) i--;
      const n = nodes[i];
      if (n.nodeType === Node.TEXT_NODE) return [n, pos - starts[i]];
      const k = [...n.parentNode.childNodes].indexOf(n);
      return [n.parentNode, pos > starts[i] ? k + 1 : k];
    };
    for (const [cls, list] of hlRanges.get(pre) || []) list.forEach((r) => CSS.highlights.get(cls).delete(r));
    const fresh = new Map();
    for (const m of text.matchAll(SQL_TOKEN)) {
      let cls = null;
      if (m[1]) cls = "sql-c";
      else if (m[2]) cls = "sql-s";
      else if (m[4]) cls = "sql-m";
      else if (m[5]) {
        const w = m[5].toLowerCase();
        cls = SQL_KW.has(w) ? "sql-k" : SQL_TYPES.has(w) ? "sql-t" : m[6] ? "sql-f" : null;
      } else if (m[7]) cls = "sql-o";
      if (!cls) continue;
      const r = new Range();
      r.setStart(...at(m.index));
      r.setEnd(...at(m.index + m[0].length));
      if (!CSS.highlights.has(cls)) CSS.highlights.set(cls, new Highlight());
      CSS.highlights.get(cls).add(r);
      if (!fresh.has(cls)) fresh.set(cls, []);
      fresh.get(cls).push(r);
    }
    hlRanges.set(pre, fresh);
  }
  // Убираем статичные span'ы Pygments и перекрашиваем при любой смене текста: ввод, сброс, сборка блоков
  function liveHighlight(pre) {
    if (!HL) return;
    pre.textContent = pre.textContent;
    highlightSql(pre);
    new MutationObserver(() => highlightSql(pre)).observe(pre, { childList: true, characterData: true, subtree: true });
  }

  // ------------------------------------------------------------ упражнения
  // Блок с первой строкой «-- упражнение: id» получает кнопку «Проверить»: запрос пользователя и блок
  // «-- решение: id» выполняются на одной базе, результаты сравниваются (порядок строк — если в решении ORDER BY).
  const EXERCISE = /^\s*--\s*упражнение:\s*([\w-]+)/i;
  const SOLUTION = /^\s*--\s*решение:\s*([\w-]+)/i;
  const solutions = new Map();

  // «-- блоки: имя=id, имя2=id2» — упражнение опирается на блоки из предыдущих упражнений. При запуске и проверке
  // они подставляются в WITH из эталонных решений (ошибка в одном шаге не ломает следующий), а кнопка
  // «Собрать из моих блоков» берёт решения пользователя, засчитанные проверкой.
  const BLOCKS_LINE = /^\s*--\s*блоки:\s*(.+)$/im;
  const SOLVED_PREFIX = "solved:";
  function parseBlocks(source) {
    const m = source.match(BLOCKS_LINE);
    if (!m) return [];
    return m[1].split(",").map((x) => x.split("=").map((y) => y.trim())).filter(([n, i]) => n && i);
  }
  const stripCode = (code) => code.replace(/^\s*--.*$/gm, "").trim().replace(/;\s*$/, "");
  const indent = (code) => code.split("\n").map((l) => "    " + l).join("\n");
  function withBlocks(code, blocks, pick) {
    const body = stripCode(code);
    if (!body) return code;   // пустая заготовка — подставлять не во что
    // блоки, которые уже определены в самом запросе (например, после сборки), второй раз не подставляем
    const todo = blocks.filter(([name]) => !new RegExp(`\\b${name}\\s+AS\\s*\\(`, "i").test(body));
    if (!todo.length) return code;
    const defs = todo.map(([name, id]) => {
      const part = pick(id);
      if (part == null) throw new Error(`Нет кода для блока ${name}.`);
      return `${name} AS (\n${indent(stripCode(part))}\n)`;
    });
    const w = body.match(/^WITH\s+/i);
    return "WITH " + defs.join(",\n") + (w ? ",\n" + body.slice(w[0].length) : "\n" + body);
  }
  const solvedKey = (id) => SOLVED_PREFIX + location.pathname + ":" + id;
  const solvedCode = (id) => { try { return localStorage.getItem(solvedKey(id)); } catch { return null; } };
  function markSolved(id, code) {
    try { localStorage.setItem(solvedKey(id), code); } catch { /* без хранилища прогресс живёт до перезагрузки */ }
    window.dispatchEvent(new CustomEvent("exercise-solved", { detail: { id } }));
  }
  const refPick = (id) => solutions.get(id);

  function norm(v) {
    if (v === null || v === undefined) return "NULL";
    if (v instanceof Date) return v.toISOString();
    if (typeof v === "number" || (typeof v === "string" && /^-?\d+(\.\d+)?(e[+-]?\d+)?$/i.test(v))) {
      return String(Math.round(Number(v) * 1e4) / 1e4);   // real и numeric сравниваем с точностью 4 знака
    }
    return typeof v === "object" ? JSON.stringify(v) : String(v);
  }

  async function lastResult(db, code) {
    const res = await db.exec(code);
    const last = [...res].reverse().find((r) => r.fields && r.fields.length);
    if (!last) throw new Error("Запрос ничего не вернул — нужен SELECT.");
    const names = last.fields.map((f) => f.name);
    return { names, rows: last.rows.map((r) => names.map((n) => norm(r[n]))) };
  }

  // Порядок строк важен, только если ORDER BY стоит у внешнего запроса: в подзапросе, CTE или окне он на порядок
  // результата не влияет. Поэтому вырезаем комментарии и строковые литералы, затем скобочные группы снизу вверх.
  function outerQuery(code) {
    let s = code.replace(/--[^\n]*/g, "").replace(/'(?:[^']|'')*'/g, "''"), prev;
    do { prev = s; s = s.replace(/\([^()]*\)/g, "()"); } while (s !== prev);
    return s;
  }
  const isOrdered = (code) => /\border\s+by\b/i.test(outerQuery(code));

  async function checkSql(id, userCode, out, status, blocks = []) {
    const solution = solutions.get(id);
    if (!solution) throw new Error("Для этого упражнения нет решения на странице.");
    const expected = withBlocks(solution, blocks, refPick);
    const code = withBlocks(userCode, blocks, refPick);
    const { db } = await getPostgres(status);
    status("Проверяю…");
    const exp = await lastResult(db, expected);
    let got;
    try {
      got = await lastResult(db, code);
    } catch (e) {
      out.innerHTML = `<div class="exercise-verdict exercise-bad">✗ Запрос с ошибкой</div><pre class="runnable-error">${esc(e.message || e)}</pre>`;
      return;
    }
    const ordered = isOrdered(expected);
    const key = (r) => JSON.stringify(r);
    const a = ordered ? exp.rows : [...exp.rows].sort((x, y) => key(x).localeCompare(key(y)));
    const b = ordered ? got.rows : [...got.rows].sort((x, y) => key(x).localeCompare(key(y)));
    let verdict, ok = false;
    if (exp.names.length !== got.names.length) {
      verdict = `✗ Ожидалось столбцов: ${exp.names.length} (${exp.names.join(", ")}), у вас: ${got.names.length} (${got.names.join(", ")}).`;
    } else if (a.length !== b.length) {
      verdict = `✗ Ожидалось строк: ${a.length}, у вас: ${b.length}. Проверьте фильтры, группировку и LIMIT.`;
    } else {
      const i = a.findIndex((r, k) => key(r) !== key(b[k]));
      if (i >= 0) {
        verdict = `✗ Значения отличаются${ordered ? " (порядок строк тоже важен)" : ""}. Строка ${i + 1}: ожидалось ` +
          `<code>${esc(a[i].join(" | "))}</code>, у вас <code>${esc(b[i].join(" | "))}</code>.`;
      } else {
        ok = true;
        markSolved(id, userCode);
        const sameNames = exp.names.every((n, k) => n.toLowerCase() === got.names[k].toLowerCase());
        verdict = sameNames ? "✓ Верно!" :
          `✓ Данные верные. Имена столбцов по условию: ${esc(exp.names.join(", "))}.`;
      }
    }
    out.innerHTML = `<div class="exercise-verdict ${ok ? "exercise-ok" : "exercise-bad"}">${verdict}</div><div class="exercise-result"></div>`;
    await runSql(code, out.querySelector(".exercise-result"), () => {});
  }

  // ------------------------------------------------------------ сохранение правок
  // Правки хранятся в localStorage этого браузера: ключ — страница + хеш исходного кода блока,
  // поэтому сохранённое не «переезжает» на другой блок, если страницу дополнят.
  const STORE_PREFIX = "runnable:";
  function hash(s) {
    let h = 5381;
    for (let i = 0; i < s.length; i++) h = ((h << 5) + h + s.charCodeAt(i)) | 0;
    return (h >>> 0).toString(36);
  }
  const storeKey = (source) => STORE_PREFIX + location.pathname + ":" + hash(source);
  function loadSaved(key) {
    try { return localStorage.getItem(key); } catch { return null; }
  }
  function saveCode(key, code) {
    try { localStorage.setItem(key, code); return true; } catch { return false; }
  }
  function dropSaved(key) {
    try { localStorage.removeItem(key); } catch { /* хранилище недоступно — нечего удалять */ }
  }

  // ------------------------------------------------------------ UI
  const RUNNERS = { python: runPython, sql: runSql };
  const LABELS = { python: "Python", sql: "SQL · PostgreSQL" };

  function setup(block, lang) {
    const pre = block.querySelector("pre");
    if (!pre || block.dataset.runnable) return;
    if (block.classList.contains("no-run") || block.closest(".no-run")) return;   // файл репозитория: {code-block} python + :class: no-run — без кнопок
    block.dataset.runnable = lang;
    const original = pre.innerHTML;
    const source = pre.textContent;   // исходный код: по нему ключ хранилища и признак упражнения
    const key = storeKey(source);
    const saved = loadSaved(key);
    if (saved !== null) pre.textContent = saved;
    pre.contentEditable = "plaintext-only";
    pre.spellcheck = false;
    if (lang === "sql") liveHighlight(pre);
    pre.title = "Код можно редактировать. Ctrl+Enter — запустить, Ctrl+S — сохранить";

    const bar = document.createElement("div");
    bar.className = "runnable-bar";
    bar.innerHTML =
      `<button type="button" class="runnable-run">▶ Запустить</button>` +
      (lang === "python" ? `<button type="button" class="runnable-stop" title="Прервать расчёт (переменные сбросятся)" hidden>■ Стоп</button>` : "") +
      `<button type="button" class="runnable-save" title="Запомнить код в этом браузере">💾 Сохранить</button>` +
      `<button type="button" class="runnable-reset" title="Вернуть исходный код и удалить сохранённое">↺ Сбросить</button>` +
      `<span class="runnable-saved"${saved !== null ? "" : " hidden"}>сохранено</span>` +
      `<span class="runnable-lang">${LABELS[lang]}</span>`;
    const exercise = lang === "sql" && (source.match(EXERCISE) || [])[1];
    const blocks = lang === "sql" ? parseBlocks(source) : [];
    if (exercise) {
      block.id = "ex-" + exercise;
      bar.querySelector(".runnable-run").insertAdjacentHTML("afterend",
        '<button type="button" class="runnable-check" title="Сравнить результат с эталонным решением">✓ Проверить</button>' +
        (blocks.length ? '<button type="button" class="runnable-assemble" title="Подставить в WITH мои засчитанные блоки">🧩 Собрать из моих блоков</button>' : ""));
    }
    const out = document.createElement("div");
    out.className = "runnable-out";
    out.hidden = true;
    block.after(bar, out);

    const runBtn = bar.querySelector(".runnable-run");
    const stopBtn = bar.querySelector(".runnable-stop");
    if (stopBtn) stopBtn.addEventListener("click", stopPython);
    const run = async () => {
      runBtn.disabled = true;
      if (stopBtn) stopBtn.hidden = false;
      out.hidden = false;
      const status = (msg) => (out.innerHTML = `<span class="runnable-muted">${esc(msg)}</span>`);
      try {
        const code = lang === "sql" ? withBlocks(pre.innerText, blocks, refPick) : pre.innerText;
        await RUNNERS[lang](code, out, status);
      } catch (e) {
        out.innerHTML = `<pre class="runnable-error">${esc(e.message || e)}</pre>`;
      } finally {
        runBtn.disabled = false;
        if (stopBtn) stopBtn.hidden = true;
      }
    };
    runBtn.addEventListener("click", run);
    if (exercise) {
      const checkBtn = bar.querySelector(".runnable-check");
      checkBtn.addEventListener("click", async () => {
        checkBtn.disabled = true;
        out.hidden = false;
        const status = (msg) => (out.innerHTML = `<span class="runnable-muted">${esc(msg)}</span>`);
        try {
          await checkSql(exercise, pre.innerText, out, status, blocks);
        } catch (e) {
          out.innerHTML = `<pre class="runnable-error">${esc(e.message || e)}</pre>`;
        } finally {
          checkBtn.disabled = false;
        }
      });
    }
    const assembleBtn = bar.querySelector(".runnable-assemble");
    if (assembleBtn) {
      assembleBtn.addEventListener("click", () => {
        out.hidden = false;
        const missing = blocks.filter(([, id]) => solvedCode(id) == null).map(([name]) => name);
        if (missing.length) {
          out.innerHTML = `<div class="exercise-verdict exercise-bad">Сначала решите и проверьте блоки: ${esc(missing.join(", "))}.</div>`;
          return;
        }
        pre.textContent = "-- Собрано из моих засчитанных блоков\n" + withBlocks(pre.innerText, blocks, solvedCode) + ";";
        out.innerHTML = '<span class="runnable-muted">Готово: блоки подставлены в WITH. Запустите или проверьте весь запрос.</span>';
      });
    }
    const savedMark = bar.querySelector(".runnable-saved");
    bar.querySelector(".runnable-save").addEventListener("click", () => {
      const ok = saveCode(key, pre.innerText);
      savedMark.textContent = ok ? "сохранено" : "браузер не даёт сохранять";
      savedMark.hidden = false;
    });
    pre.addEventListener("input", () => {
      if (!savedMark.hidden && savedMark.textContent === "сохранено") savedMark.textContent = "есть несохранённые правки";
    });
    bar.querySelector(".runnable-reset").addEventListener("click", () => {
      dropSaved(key);
      savedMark.hidden = true;
      if (HL && lang === "sql") pre.textContent = source; else pre.innerHTML = original;
      out.hidden = true;
      out.innerHTML = "";
    });
    pre.addEventListener("keydown", (e) => {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "s") {
        e.preventDefault();
        bar.querySelector(".runnable-save").click();
      } else if ((e.ctrlKey || e.metaKey) && e.key === "Enter") {
        e.preventDefault();
        run();
      } else if (e.key === "Tab") {
        e.preventDefault();
        document.execCommand("insertText", false, "    ");
      }
    });
  }

  // ------------------------------------------------------------ пайплайн мини-проекта
  // <div class="sql-pipeline" data-steps="id|подпись;id|подпись"></div> — шаги загораются по мере решения упражнений.
  function renderPipeline(el) {
    const steps = el.dataset.steps.split(";").map((x) => x.split("|").map((y) => y.trim()));
    const done = steps.filter(([id]) => solvedCode(id) != null).length;
    el.innerHTML = '<div class="pipe-row">' + steps.map(([id, label], i) => {
      const ok = solvedCode(id) != null;
      return (i ? '<span class="pipe-arrow">→</span>' : "") +
        `<a class="pipe-node${ok ? " pipe-done" : ""}${i === steps.length - 1 ? " pipe-final" : ""}" href="#ex-${esc(id)}">` +
        `<span class="pipe-mark">${ok ? "✓" : i + 1}</span>${esc(label)}</a>`;
    }).join("") + "</div>" +
      `<div class="pipe-progress">Решено ${done} из ${steps.length}${done === steps.length ? " — запрос собран 🎉" : ""}` +
      (done ? ' <button type="button" class="pipe-reset" title="Снять отметки ✓ у шагов этого пайплайна">↺ Сбросить прогресс</button>' : "") +
      "</div>";
    const btn = el.querySelector(".pipe-reset");
    if (btn) {
      // Двойное нажатие вместо confirm(): случайный клик ничего не стирает
      btn.addEventListener("click", () => {
        if (!btn.dataset.armed) {
          btn.dataset.armed = "1";
          btn.textContent = "Точно сбросить? Нажмите ещё раз";
          setTimeout(() => { if (btn.isConnected) { delete btn.dataset.armed; btn.textContent = "↺ Сбросить прогресс"; } }, 4000);
          return;
        }
        steps.forEach(([id]) => { try { localStorage.removeItem(solvedKey(id)); } catch { /* нечего удалять */ } });
        window.dispatchEvent(new CustomEvent("exercise-solved", { detail: { id: null } }));
      });
    }
  }
  function initPipelines() {
    const all = document.querySelectorAll(".sql-pipeline[data-steps]");
    all.forEach(renderPipeline);
    window.addEventListener("exercise-solved", () => all.forEach(renderPipeline));
  }

  // ------------------------------------------------------------ черновик
  // <div class="sql-scratch" data-id="…"></div> — свободное поле для проб: та же демо-база, что у упражнений,
  // код сохраняется сам при каждой правке. Запускается весь код или только выделенный кусок.
  // «Закрепить» прижимает черновик к низу экрана, чтобы он был под рукой у любой задачи раздела.
  const SCRATCH_PREFIX = "scratch:";
  const SCRATCH_HINT = "-- Черновик: пробуйте здесь что угодно, код сохраняется сам.\n" +
    "-- Ctrl+Enter — запустить (если выделить кусок — только его).\n\nSELECT 1 AS проба;";
  const TABLES_SQL = `SELECT table_schema || '.' || table_name AS таблица,
       string_agg(column_name || ' ' || data_type, ', ' ORDER BY ordinal_position) AS столбцы
FROM information_schema.columns
WHERE table_schema NOT IN ('pg_catalog', 'information_schema')
GROUP BY table_schema, table_name
ORDER BY 1`;

  function setupScratch(el) {
    const key = SCRATCH_PREFIX + location.pathname + ":" + (el.dataset.id || "main");
    el.innerHTML =
      '<div class="scratch-head"><span class="scratch-title">✏️ Черновик</span>' +
      '<span class="scratch-note">демо-база страницы · сохраняется в этом браузере</span></div>' +
      '<div class="highlight-sql notranslate"><div class="highlight"><pre></pre></div></div>' +
      '<div class="runnable-bar">' +
      '<button type="button" class="runnable-run" title="Ctrl+Enter. Если выделен кусок кода — запускается только он">▶ Запустить</button>' +
      '<button type="button" class="scratch-tables" title="Какие таблицы и столбцы есть в демо-базе">📋 Таблицы</button>' +
      '<button type="button" class="scratch-pin" title="Держать черновик внизу экрана">📌 Закрепить</button>' +
      '<button type="button" class="scratch-clear" title="Стереть черновик">🗑 Очистить</button>' +
      '<span class="runnable-saved" hidden>сохранено</span>' +
      '<span class="runnable-lang">SQL · PostgreSQL</span></div>' +
      '<div class="runnable-out" hidden></div>' +
      '<span class="scratch-resize" title="Потяните, чтобы изменить размер"></span>';
    const pre = el.querySelector("pre");
    const out = el.querySelector(".runnable-out");
    const savedMark = el.querySelector(".runnable-saved");
    pre.textContent = loadSaved(key) ?? SCRATCH_HINT;
    pre.contentEditable = "plaintext-only";
    pre.spellcheck = false;
    liveHighlight(pre);

    let timer;
    pre.addEventListener("input", () => {
      clearTimeout(timer);
      timer = setTimeout(() => {
        savedMark.textContent = saveCode(key, pre.innerText) ? "сохранено" : "браузер не даёт сохранять";
        savedMark.hidden = false;
      }, 400);
    });

    const runBtn = el.querySelector(".runnable-run");
    const exec = async (code) => {
      runBtn.disabled = true;
      out.hidden = false;
      const status = (msg) => (out.innerHTML = `<span class="runnable-muted">${esc(msg)}</span>`);
      try {
        await runSql(code, out, status);
      } catch (e) {
        out.innerHTML = `<pre class="runnable-error">${esc(e.message || e)}</pre>`;
      } finally {
        runBtn.disabled = false;
      }
    };
    const run = () => {
      const sel = window.getSelection();
      const picked = sel && !sel.isCollapsed && pre.contains(sel.anchorNode) && pre.contains(sel.focusNode)
        ? sel.toString().trim() : "";
      exec(picked || pre.innerText);
    };
    runBtn.addEventListener("click", run);
    el.querySelector(".scratch-tables").addEventListener("click", () => exec(TABLES_SQL));

    // Закреплённый черновик перетаскивается за заголовок и тянется за угол;
    // место и размер запоминаются в этом браузере
    const posKey = key + ":pos", sizeKey = key + ":size";
    const head = el.querySelector(".scratch-head");
    const grip = el.querySelector(".scratch-resize");
    const place = (x, y) => {
      x = Math.min(Math.max(0, x), window.innerWidth - el.offsetWidth);
      y = Math.min(Math.max(0, y), window.innerHeight - head.offsetHeight - 8);
      el.classList.add("scratch-moved");
      el.style.left = x + "px";
      el.style.top = y + "px";
      return [x, y];
    };
    const resize = (w, h) => {
      const r = el.getBoundingClientRect();
      w = Math.max(Math.min(280, window.innerWidth), Math.min(w, window.innerWidth - r.left));
      h = Math.max(Math.min(200, window.innerHeight), Math.min(h, window.innerHeight - r.top));
      el.classList.add("scratch-sized");
      el.style.width = w + "px";
      el.style.height = h + "px";
      return [w, h];
    };
    // Тянем мышью или пальцем: onMove получает смещение от точки нажатия, его результат сохраняется в storeKey
    function draggable(handle, onStart, onMove, store) {
      handle.addEventListener("pointerdown", (e) => {
        if (!el.classList.contains("scratch-pinned") || e.button !== 0) return;
        e.preventDefault();
        onStart();
        const r = el.getBoundingClientRect();
        const x0 = e.clientX, y0 = e.clientY;
        let last;
        handle.setPointerCapture(e.pointerId);
        const move = (ev) => { last = onMove(r, ev.clientX - x0, ev.clientY - y0); };
        const up = () => {
          handle.removeEventListener("pointermove", move);
          handle.removeEventListener("pointerup", up);
          handle.removeEventListener("pointercancel", up);
          if (last) saveCode(store, JSON.stringify(last));
        };
        handle.addEventListener("pointermove", move);
        handle.addEventListener("pointerup", up);
        handle.addEventListener("pointercancel", up);
      });
    }
    // из положения «внизу по центру» переходим к явным координатам, чтобы угол оставался под пальцем
    const anchor = () => {
      if (el.classList.contains("scratch-moved")) return;
      const r = el.getBoundingClientRect();
      place(r.left, r.top);
    };
    draggable(head, () => {}, (r, dx, dy) => place(r.left + dx, r.top + dy), posKey);
    draggable(grip, anchor, (r, dx, dy) => resize(r.width + dx, r.height + dy), sizeKey);

    const pinBtn = el.querySelector(".scratch-pin");
    pinBtn.addEventListener("click", () => {
      const pinned = el.classList.toggle("scratch-pinned");
      pinBtn.textContent = pinned ? "📌 Открепить" : "📌 Закрепить";
      head.title = pinned ? "Перетащите, чтобы подвинуть черновик" : "";
      el.classList.remove("scratch-moved", "scratch-sized");
      el.style.left = el.style.top = el.style.width = el.style.height = "";
      if (!pinned) return;
      const pos = loadSaved(posKey), size = loadSaved(sizeKey);
      if (pos) place(...JSON.parse(pos));
      if (size) { anchor(); resize(...JSON.parse(size)); }
    });
    // после поворота телефона или сужения окна возвращаем черновик в пределы экрана
    window.addEventListener("resize", () => {
      if (el.classList.contains("scratch-sized")) { const r = el.getBoundingClientRect(); resize(r.width, r.height); }
      if (el.classList.contains("scratch-moved")) { const r = el.getBoundingClientRect(); place(r.left, r.top); }
    });

    // Двойное нажатие вместо confirm(), как у сброса пайплайна
    const clearBtn = el.querySelector(".scratch-clear");
    clearBtn.addEventListener("click", () => {
      if (!clearBtn.dataset.armed) {
        clearBtn.dataset.armed = "1";
        clearBtn.textContent = "Точно стереть? Нажмите ещё раз";
        setTimeout(() => { delete clearBtn.dataset.armed; clearBtn.textContent = "🗑 Очистить"; }, 4000);
        return;
      }
      delete clearBtn.dataset.armed;
      clearBtn.textContent = "🗑 Очистить";
      dropSaved(key);
      pre.textContent = "";
      savedMark.hidden = true;
      out.hidden = true;
      out.innerHTML = "";
      pre.focus();
    });

    pre.addEventListener("keydown", (e) => {
      if ((e.ctrlKey || e.metaKey) && e.key === "Enter") {
        e.preventDefault();
        run();
      } else if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "s") {
        e.preventDefault();   // и так сохраняется само; не даём браузеру сохранять страницу
      } else if (e.key === "Tab") {
        e.preventDefault();
        document.execCommand("insertText", false, "    ");
      }
    });
  }

  function init() {
    document.querySelectorAll(".sql-scratch").forEach(setupScratch);
    document.querySelectorAll(BLOCKS.sql).forEach((b) => {
      const pre = b.querySelector("pre");
      // textContent, а не innerText: решение лежит в свёрнутом блоке, у скрытого элемента innerText пустой
      const m = pre && pre.textContent.match(SOLUTION);
      if (m) solutions.set(m[1], pre.textContent);
    });
    for (const [lang, selector] of Object.entries(BLOCKS)) {
      document.querySelectorAll(selector).forEach((b) => b.closest("article") && !b.closest(".sql-scratch") && setup(b, lang));
    }
    initPipelines();
  }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", init);
  else init();
})();
