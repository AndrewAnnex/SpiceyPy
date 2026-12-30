/*
 * Renders the benchmark results from the spiceypy-benchmarks repo into
 * <div class="spiceypy-benchmarks">, starting with the version these docs are for.
 * The results are fetched when the page is viewed, so they can be newer than the docs.
 */
(() => {
  const BASE = "https://raw.githubusercontent.com/AndrewAnnex/spiceypy-benchmarks/main/results";

  // closer to 1x than this, a difference is likely noise: two runs of the same
  // code on GitHub's runners differ by up to about 30% for a few functions
  const NOISE = 0.25;

  const el = (tag, props = {}, ...children) => {
    const node = Object.assign(document.createElement(tag), props);
    node.append(...children);
    return node;
  };

  const time = (seconds) => {
    if (seconds === undefined) return "–";
    const [scale, unit] =
      seconds < 1e-6 ? [1e9, "ns"] : seconds < 1e-3 ? [1e6, "µs"] : seconds < 1 ? [1e3, "ms"] : [1, "s"];
    return `${Number((seconds * scale).toPrecision(3))} ${unit}`;
  };

  const ratio = (value) => (value === undefined ? "–" : `${value.toFixed(value < 9.95 ? 1 : 0)}×`);

  const middle = (values) => {
    const sorted = [...values].sort((a, b) => a - b);
    const half = sorted.length >> 1;
    return sorted.length % 2 ? sorted[half] : (sorted[half - 1] + sorted[half]) / 2;
  };

  const load = async (file) => {
    const response = await fetch(`${BASE}/${file}`);
    if (!response.ok) throw new Error(`${file}: HTTP ${response.status}`);
    return response.json();
  };

  // one row per function; the "_v" groups time one call on arrays
  const rows = (result, vectorized) =>
    Object.entries(result.groups)
      .filter(([name]) => name.endsWith("_v") === vectorized)
      .map(([name, runs]) => {
        const median = (variant) => runs[variant]?.median;
        const ctypes = median("spiceypy");
        const cyice = median("cyice");
        return {
          name: vectorized ? name.slice(0, -2) : name,
          ctypes,
          cyice,
          direct: median(vectorized ? "cyice_v" : "cyice_s"),
          speedup: ctypes && cyice ? ctypes / cyice : undefined,
          runs,
        };
      });

  const table = (data, columns, sort, onSort) => {
    const { key, down } = sort;
    const sorted = [...data].sort((a, b) => {
      // rows without a value stay at the bottom either way
      if (a[key] === undefined || b[key] === undefined) return (a[key] === undefined) - (b[key] === undefined);
      const order = key === "name" ? a.name.localeCompare(b.name) : a[key] - b[key];
      return down ? -order : order;
    });
    const head = el("tr");
    for (const column of columns) {
      const active = column.key === key;
      // both carets always show, so it's clear that every column sorts
      const carets = el(
        "span",
        { className: "bm-carets", ariaHidden: "true" },
        el("span", { className: active && !down ? "bm-active" : "" }, "▲"),
        el("span", { className: active && down ? "bm-active" : "" }, "▼"),
      );
      const button = el(
        "button",
        { type: "button", title: `Sort by ${column.label}`, onclick: () => onSort(column.key) },
        column.label,
        carets,
      );
      button.dataset.key = column.key;
      const cell = el("th", { scope: "col" }, button);
      if (active) cell.setAttribute("aria-sort", down ? "descending" : "ascending");
      head.append(cell);
    }
    const body = el("tbody");
    for (const row of sorted) {
      const line = el("tr");
      for (const column of columns) {
        const cell = el("td", {}, column.show ? column.show(row[column.key]) : row[column.key]);
        const run = row.runs[column.variant];
        if (run) cell.title = `median of ${run.calls.toLocaleString()} calls, IQR ${time(run.iqr)}`;
        if (column.key === "speedup" && row.speedup > 1 + NOISE) cell.className = "bm-faster";
        if (column.key === "speedup" && row.speedup < 1 - NOISE) cell.className = "bm-slower";
        line.append(cell);
      }
      body.append(line);
    }
    return el("div", { className: "bm-scroll" }, el("table", {}, el("thead", {}, head), body));
  };

  const SECTIONS = [
    {
      title: "Single calls",
      note: "Mostly calls with scalar inputs.",
      vectorized: false,
      direct: { label: "cyice _s", variant: "cyice_s" },
    },
    {
      title: "Array calls",
      note: "One call on whole arrays. Only a few ctypes functions take arrays, so most have nothing to compare with.",
      vectorized: true,
      direct: { label: "cyice _v", variant: "cyice_v" },
    },
  ];

  const render = (target, result, filter, sorts, redraw) => {
    const day = (date) => date.slice(0, 10);
    const commit = el(
      "a",
      { href: `https://github.com/AndrewAnnex/SpiceyPy/commit/${result.commit}` },
      result.commit.slice(0, 7),
    );
    target.replaceChildren(
      el(
        "p",
        { className: "bm-about" },
        `SpiceyPy ${result.version} (commit `,
        commit,
        `, ${day(result.commit_date)}), run ${day(result.run_date)} on ${result.cpu}, ${result.system}, ` +
          `Python ${result.python}, NumPy ${result.numpy}.`,
      ),
    );
    SECTIONS.forEach((section, index) => {
      const box = el("section");
      box.dataset.section = index;
      target.append(box);
      const all = rows(result, section.vectorized);
      const compared = all.filter((row) => row.speedup !== undefined);
      const shown = all.filter((row) => row.name.includes(filter));
      const columns = [
        { key: "name", label: "Function" },
        { key: "speedup", label: "Speedup", show: ratio },
        { key: "ctypes", label: "ctypes", variant: "spiceypy", show: time },
        { key: "cyice", label: "cyice", variant: "cyice", show: time },
        { key: "direct", ...section.direct, show: time },
      ];
      const summary = compared.length
        ? ` Median speedup of cyice over ctypes: ${ratio(middle(compared.map((row) => row.speedup)))}` +
          ` across ${compared.length} functions.`
        : "";
      box.append(
        el("h3", {}, section.title),
        el("p", { className: "bm-note" }, section.note + summary),
        shown.length
          ? table(shown, columns, sorts[index], (key) => {
              const same = sorts[index].key === key;
              sorts[index] = { key, down: same ? !sorts[index].down : key !== "name" };
              redraw();
              // the redraw replaced the button that was pressed
              target.querySelector(`[data-section="${index}"] [data-key="${key}"]`).focus();
            })
          : el("p", {}, "No matching functions."),
      );
    });
  };

  const start = async (root) => {
    // Sphinx sets DOCUMENTATION_OPTIONS on every page, from "release" in conf.py
    const wanted = `v${DOCUMENTATION_OPTIONS.VERSION}`;
    const status = el("p", {}, "Loading benchmark results…");
    root.replaceChildren(status);
    try {
      const index = await load("index.json");
      const select = el("select", {}, ...index.map((entry) => el("option", { value: entry.file }, entry.name)));
      const search = el("input", { type: "search", placeholder: "e.g. spkpos" });
      const content = el("div");
      const sorts = SECTIONS.map(() => ({ key: "name", down: false }));
      let result;
      const redraw = () => render(content, result, search.value.trim().toLowerCase(), sorts, redraw);
      const show = async () => {
        const file = select.value;
        try {
          const loaded = await load(file);
          // a slower, earlier request must not replace a later choice
          if (file !== select.value) return;
          result = loaded;
          redraw();
        } catch (error) {
          result = undefined;
          content.replaceChildren(el("p", {}, `Could not load these results (${error.message}).`));
        }
      };
      select.onchange = show;
      search.oninput = () => result && redraw();

      const match = index.find((entry) => entry.name === wanted);
      if (match) select.value = match.file;
      root.replaceChildren(
        ...(!match ? [el("p", {}, `There are no results for ${wanted} yet, so these are for ${index[0].name}.`)] : []),
        el(
          "div",
          { className: "bm-controls" },
          el("label", {}, "Version", select),
          el("label", {}, "Find a function", search),
        ),
        content,
      );
      await show();
    } catch (error) {
      status.textContent = `Could not load the benchmark results (${error.message}).`;
    }
  };

  document.querySelectorAll(".spiceypy-benchmarks").forEach(start);
})();
