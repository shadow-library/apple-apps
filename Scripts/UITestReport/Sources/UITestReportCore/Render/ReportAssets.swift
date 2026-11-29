enum ReportAssets {
  static let css = """
    :root {
      --bg: #f6f6f4; --surface: #ffffff; --text: #1d1d1f; --muted: #5f6368; --line: #d9d9d6;
      --pass: #1e7a3c; --pass-bg: #e3f3e8; --fail: #b3261e; --fail-bg: #fbe4e2; --skip: #5f6368; --skip-bg: #ececea;
      --info: #1a5fb4; --info-bg: #e2ecf9; --warn: #8a5300; --warn-bg: #fbefd9; --focus: #1a5fb4;
    }
    @media (prefers-color-scheme: dark) {
      :root {
        --bg: #161617; --surface: #222224; --text: #f2f2f2; --muted: #a8abb0; --line: #3a3a3d;
        --pass: #7ed79a; --pass-bg: #17351f; --fail: #ff9b92; --fail-bg: #3d1a17; --skip: #b5b8bc; --skip-bg: #2d2d30;
        --info: #9cc3ff; --info-bg: #182b45; --warn: #ffcc7a; --warn-bg: #3a2b12; --focus: #9cc3ff;
      }
    }
    * { box-sizing: border-box; }
    body { margin: 0; background: var(--bg); color: var(--text); font: 15px/1.45 -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif; }
    a { color: var(--info); }
    a:focus-visible, button:focus-visible, input:focus-visible, textarea:focus-visible, summary:focus-visible { outline: 3px solid var(--focus); outline-offset: 2px; }
    code { font: 12px/1.4 ui-monospace, Menlo, monospace; overflow-wrap: anywhere; }
    .skip-link { position: absolute; left: -999px; }
    .skip-link:focus { left: 16px; top: 8px; background: var(--surface); padding: 4px 8px; }
    header.page, main { padding: 16px; max-width: 1600px; margin: 0 auto; }
    header.page h1 { margin: 0 0 8px; font-size: 24px; }
    .facts { display: flex; flex-wrap: wrap; gap: 4px 20px; margin: 0 0 12px; }
    .facts div { display: flex; gap: 6px; }
    .facts dt { color: var(--muted); }
    .facts dd { margin: 0; }
    .devices { display: grid; grid-template-columns: repeat(auto-fit, minmax(260px, 1fr)); gap: 12px; margin-bottom: 12px; }
    .device, .change, .flow { background: var(--surface); border: 1px solid var(--line); border-radius: 10px; padding: 12px 16px; }
    .device h2 { margin: 0 0 4px; font-size: 16px; }
    .device p { margin: 4px 0; }
    .views { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; position: sticky; top: 0; background: var(--bg); padding: 8px 0; z-index: 1; }
    .views a, .views button { font: inherit; padding: 6px 14px; border-radius: 999px; border: 1px solid var(--line); background: var(--surface); color: var(--text);
      text-decoration: none; cursor: pointer; }
    .views a[aria-current="page"] { background: var(--text); color: var(--bg); border-color: var(--text); }
    .views button { margin-left: auto; }
    .count { display: inline-block; min-width: 1.6em; text-align: center; border-radius: 999px; background: var(--info-bg); color: var(--info); font-size: 12px; }
    .panel > h2 { font-size: 20px; margin: 8px 0 12px; }
    .panel > article { margin-bottom: 16px; }
    .badge { display: inline-block; padding: 1px 8px; border-radius: 999px; font-size: 12px; font-weight: 600; vertical-align: middle; }
    .badge.pass { background: var(--pass-bg); color: var(--pass); }
    .badge.fail { background: var(--fail-bg); color: var(--fail); }
    .badge.skip { background: var(--skip-bg); color: var(--skip); }
    .badge.info { background: var(--info-bg); color: var(--info); }
    .badge.warn { background: var(--warn-bg); color: var(--warn); }
    .pass-text { color: var(--pass); } .fail-text { color: var(--fail); } .muted { color: var(--muted); }
    .banner { padding: 8px 12px; border-radius: 8px; }
    .banner.fail { background: var(--fail-bg); color: var(--fail); }
    .banner.warn { background: var(--warn-bg); color: var(--warn); }
    .banner.info { background: var(--info-bg); color: var(--info); }
    .empty { padding: 24px; text-align: center; background: var(--surface); border: 1px dashed var(--line); border-radius: 10px; }
    .empty.nothing { color: var(--pass); font-weight: 600; }
    .flow h3, .change h3 { margin: 0 0 4px; font-size: 17px; }
    .columns { display: grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap: 16px; margin-top: 8px; }
    .column { min-width: 0; }
    .column h4 { margin: 0 0 4px; }
    .column.absent { border: 1px dashed var(--line); border-radius: 8px; padding: 8px 12px; }
    video { width: 100%; max-height: 480px; background: #000; border-radius: 8px; }
    ol.steps, ol.step-changes { padding-left: 0; list-style: none; }
    .step, .step-change { border-top: 1px solid var(--line); padding: 10px 0; }
    .step h5, .step-change h4 { margin: 0 0 4px; font-size: 15px; }
    .expected { margin: 4px 0; font-style: italic; }
    .failures, .notes { margin: 4px 0; padding-left: 18px; }
    .thumb img { display: block; max-width: 100%; max-height: 360px; border: 1px solid var(--line); border-radius: 6px; margin: 6px 0; }
    .compare { display: flex; flex-wrap: wrap; gap: 12px; }
    .compare figure { margin: 0; flex: 1 1 220px; max-width: 420px; }
    .compare img { display: block; max-width: 100%; max-height: 480px; border: 1px solid var(--line); border-radius: 6px; }
    .compare figcaption { color: var(--muted); font-size: 13px; }
    .seek { display: inline-block; margin: 4px 0; }
    .review { border: 1px solid var(--line); border-radius: 8px; margin: 6px 0 0; padding: 4px 10px 8px; display: flex; flex-wrap: wrap; gap: 6px 14px; align-items: center; }
    .review legend { color: var(--muted); font-size: 12px; }
    .review .note { display: flex; gap: 6px; align-items: center; flex: 1 1 200px; }
    .review textarea { flex: 1; font: inherit; background: var(--bg); color: var(--text); border: 1px solid var(--line); border-radius: 6px; padding: 2px 6px; }
    .review[data-state="right"] { border-color: var(--pass); }
    .review[data-state="wrong"] { border-color: var(--fail); }
    dialog { background: var(--surface); color: var(--text); border: 1px solid var(--line); border-radius: 10px; width: min(720px, 92vw); }
    dialog textarea { width: 100%; font: 12px/1.4 ui-monospace, Menlo, monospace; background: var(--bg); color: var(--text); }
    .js [data-view][hidden] { display: none; }
    """

  static let script = """
    (function () {
      document.documentElement.classList.add("js");
      var body = document.body;
      var panels = Array.prototype.slice.call(document.querySelectorAll("section.panel[data-view]"));
      var links = Array.prototype.slice.call(document.querySelectorAll("[data-view-link]"));
      function show(view) {
        panels.forEach(function (panel) { panel.hidden = panel.dataset.view !== view; });
        links.forEach(function (link) {
          if (link.dataset.viewLink === view) link.setAttribute("aria-current", "page"); else link.removeAttribute("aria-current");
        });
      }
      function route() {
        var hash = decodeURIComponent(location.hash.slice(1));
        if (hash === "changes" || hash === "all") return show(hash);
        var target = hash ? document.getElementById(hash) : null;
        var panel = target ? target.closest("section.panel") : null;
        show(panel ? panel.dataset.view : body.dataset.defaultView);
        if (target) target.scrollIntoView();
      }
      window.addEventListener("hashchange", route);
      route();

      document.addEventListener("click", function (event) {
        var link = event.target.closest("a.seek");
        if (!link) return;
        var video = document.getElementById(link.dataset.video);
        if (!video) return;
        event.preventDefault();
        video.currentTime = parseFloat(link.dataset.t) || 0;
        video.scrollIntoView({ block: "nearest" });
        var playing = video.play();
        if (playing && playing.catch) playing.catch(function () {});
      });

      var storeKey = body.dataset.reviewStore;
      function load() {
        try { return JSON.parse(localStorage.getItem(storeKey) || "{}") || {}; } catch (error) { return {}; }
      }
      function save(state) {
        try { localStorage.setItem(storeKey, JSON.stringify(state)); } catch (error) {}
      }
      var state = load();
      var fieldsets = Array.prototype.slice.call(document.querySelectorAll("fieldset.review"));
      function paint(fieldset) {
        var entry = state[fieldset.dataset.reviewKey] || {};
        fieldset.dataset.state = entry.verdict || "";
        Array.prototype.forEach.call(fieldset.querySelectorAll("input[type=radio]"), function (radio) { radio.checked = radio.value === entry.verdict; });
        var note = fieldset.querySelector("textarea");
        if (note !== document.activeElement) note.value = entry.note || "";
      }
      function update(fieldset) {
        var checked = fieldset.querySelector("input[type=radio]:checked");
        var note = fieldset.querySelector("textarea").value;
        var key = fieldset.dataset.reviewKey;
        if (!checked && !note) delete state[key]; else state[key] = { verdict: checked ? checked.value : "", note: note, label: fieldset.dataset.reviewLabel };
        save(state);
        fieldsets.forEach(function (other) { if (other.dataset.reviewKey === key) paint(other); });
      }
      fieldsets.forEach(function (fieldset) {
        paint(fieldset);
        fieldset.addEventListener("change", function () { update(fieldset); });
        fieldset.addEventListener("input", function () { update(fieldset); });
      });

      function markdown() {
        var lines = ["# " + body.dataset.reviewTitle, ""];
        var keys = Object.keys(state).sort();
        if (!keys.length) lines.push("No steps reviewed yet.");
        keys.forEach(function (key) {
          var entry = state[key];
          var verdict = entry.verdict === "right" ? "looks right" : entry.verdict === "wrong" ? "LOOKS WRONG" : "noted";
          var mark = entry.verdict === "right" ? "[x]" : "[ ]";
          lines.push("- " + mark + " " + (entry.label || key) + " — " + verdict + (entry.note ? ": " + entry.note.replace(/\\s+/g, " ") : ""));
        });
        return lines.join("\\n") + "\\n";
      }
      document.getElementById("copy-review").addEventListener("click", function () {
        var text = markdown();
        var dialog = document.getElementById("review-dialog");
        var area = document.getElementById("review-text");
        var status = document.getElementById("review-dialog-status");
        area.value = text;
        status.textContent = "Select the text and copy it.";
        if (dialog.showModal) dialog.showModal(); else dialog.setAttribute("open", "");
        area.focus();
        area.select();
        if (navigator.clipboard && navigator.clipboard.writeText) {
          navigator.clipboard.writeText(text).then(function () { status.textContent = "Copied to the clipboard."; }, function () {});
        }
      });
    })();
    """
}
