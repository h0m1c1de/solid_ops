(function () {
  "use strict";

  var root = document.documentElement;
  var LIVE = "[data-live]";

  /* Remembered switches */

  function stored(name, value) {
    try {
      if (value === undefined) return window.localStorage.getItem("solid_ops_" + name);
      window.localStorage.setItem("solid_ops_" + name, value);
    } catch (error) { /* Storage can be blocked; the switch then lasts for the page */ }
  }

  var paused = stored("live") === "off";
  var seconds = parseFloat(document.body.dataset.liveSeconds) || 0;

  function isDark() {
    return root.dataset.theme ? root.dataset.theme === "dark" : window.matchMedia("(prefers-color-scheme: dark)").matches;
  }

  // Rows of links scroll sideways on a phone. Brings the current one into view.
  function showCurrent() {
    document.querySelectorAll(".menus, .tabs").forEach(function (row) {
      var link = row.querySelector("[aria-current]");
      if (link) row.scrollLeft = link.offsetLeft - (row.clientWidth - link.offsetWidth) / 2;
    });
  }

  function setUp() {
    document.querySelectorAll("[data-script]").forEach(function (element) { element.hidden = false; });
    document.querySelectorAll("[data-toggle=live]").forEach(function (button) {
      button.hidden = !seconds;
      button.textContent = paused ? "Resume updates" : "Pause updates";
    });
    document.querySelectorAll("[data-toggle=theme]").forEach(function (button) {
      button.textContent = isDark() ? "Light look" : "Dark look";
    });
    makeSortable();
    // A box that scrolls sideways has to be reachable with the keyboard.
    document.querySelectorAll(".scroll").forEach(function (box) {
      if (box.scrollWidth > box.clientWidth) box.tabIndex = 0;
    });
  }

  document.addEventListener("click", function (event) {
    var button = event.target.closest("[data-toggle]");
    if (!button) return;

    if (button.dataset.toggle === "theme") {
      root.dataset.theme = isDark() ? "light" : "dark";
      // A cookie, so the server can draw the next page in this theme from the start.
      document.cookie = "solid_ops_theme=" + root.dataset.theme + "; path=/; max-age=31536000; samesite=lax";
    } else {
      paused = !paused;
      stored("live", paused ? "off" : "on");
    }
    setUp();
  });

  var remembered = document.cookie.match(/(?:^|; )solid_ops_theme=(light|dark)/);
  if (remembered) root.dataset.theme = remembered[1];

  /* Confirmation */

  function confirmThen(message, label, proceed) {
    var dialog = document.createElement("dialog");
    var text = document.createElement("p");
    var actions = document.createElement("div");
    var yes = document.createElement("button");
    var no = document.createElement("button");
    text.textContent = message;
    text.id = "confirm-text";
    dialog.setAttribute("aria-labelledby", text.id);
    actions.className = "actions";
    yes.className = "button primary";
    yes.textContent = label;
    no.className = "button";
    no.textContent = "Keep things as they are";
    actions.append(yes, no);
    dialog.append(text, actions);
    document.body.append(dialog);
    dialog.addEventListener("close", function () { dialog.remove(); });
    no.addEventListener("click", function () { dialog.close(); });
    yes.addEventListener("click", function () { dialog.close(); proceed(); });
    dialog.showModal();
    no.focus();
  }

  document.addEventListener("submit", function (event) {
    var form = event.target;
    var button = event.submitter;
    var message = (button && button.dataset.confirm) || form.dataset.confirm;

    if (message && form.dataset.confirmed !== "yes") {
      event.preventDefault();
      confirmThen(message, button ? button.textContent.trim() : "Continue", function () {
        form.dataset.confirmed = "yes";
        form.requestSubmit(button || undefined);
        delete form.dataset.confirmed;
      });
    } else if (form.matches("[data-soft]")) {
      event.preventDefault();
      visit(form.action + "?" + new URLSearchParams(filled(form)));
    }
  });

  function filled(form) {
    return Array.from(new FormData(form)).filter(function (pair) { return pair[1] !== ""; });
  }

  document.addEventListener("change", function (event) {
    if (event.target.matches("form[data-soft] select")) event.target.form.requestSubmit();
    if (event.target.matches("td.pick input")) countChecked();
  });

  function countChecked() {
    var count = document.querySelectorAll("td.pick input:checked").length;
    document.querySelectorAll("[data-checked]").forEach(function (element) {
      element.textContent = count + " checked";
    });
  }

  /* Moving between views of one page without losing the place */

  var request = null;

  function load(url, headers) {
    if (request) request.abort();
    request = new AbortController();
    return window.fetch(url, { headers: headers, cache: "no-store", credentials: "same-origin", signal: request.signal }).then(function (response) {
      if (!response.ok || !/text\/html/.test(response.headers.get("Content-Type"))) throw new Error("Unexpected answer");
      return response.text().then(function (html) {
        return { page: new DOMParser().parseFromString(html, "text/html"), url: response.url };
      });
    });
  }

  // options.back is set when the browser has already moved to the address.
  function visit(url, options) {
    var search = document.activeElement && document.activeElement.name;

    return load(url, {}).then(function (answer) {
      var next = answer.page.getElementById("content");
      if (!next) throw new Error("Not a dashboard page");
      if (!(options && options.back)) window.history.pushState({}, "", answer.url);
      document.title = answer.page.title;
      document.getElementById("content").replaceWith(document.importNode(next, true));
      remember(document.getElementById("content"));
      replaceRegion(document.getElementById("nav"), answer.page);
      setUp();
      showCurrent();
      schedule();

      var panel = document.getElementById("panel");
      var field = search && document.querySelector("form[data-soft] [name='" + search + "']");
      if (field) focusField(field);
      else if (panel) panel.focus({ preventScroll: window.innerWidth > 960 });
    }).catch(function (error) {
      if (error.name !== "AbortError") window.location.href = url;
    });
  }

  function focusField(field) {
    field.focus();
    if (field.type === "search" || field.type === "text") field.setSelectionRange(field.value.length, field.value.length);
  }

  document.addEventListener("click", function (event) {
    var link = event.target.closest("a[data-soft]");
    if (!link || event.defaultPrevented || event.button || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;

    event.preventDefault();
    visit(link.href);
  });

  window.addEventListener("popstate", function () { visit(window.location.href, { back: true }); });

  document.addEventListener("keydown", function (event) {
    var typing = /^(INPUT|SELECT|TEXTAREA)$/.test(event.target.tagName);
    if (event.metaKey || event.ctrlKey || event.altKey || document.querySelector("dialog[open]")) return;

    if (event.key === "/" && !typing) {
      var field = document.querySelector("main input[type=search]");
      if (field) {
        event.preventDefault();
        focusField(field);
      }
    } else if (event.key === "Escape" && !typing) {
      var close = document.querySelector("a[data-close]");
      if (close) visit(close.href);
    }
  });

  /* Live regions */

  var timer = null;

  function schedule(wait) {
    window.clearTimeout(timer);
    if (seconds && document.querySelector("main " + LIVE)) timer = window.setTimeout(refresh, wait || seconds * 1000);
  }

  // True while an update would take something away from the person.
  function busy() {
    var selection = window.getSelection();
    return paused || document.hidden || document.querySelector("dialog[open], td.pick input:checked") !== null ||
      (selection && !selection.isCollapsed) || /^(INPUT|SELECT|TEXTAREA)$/.test(document.activeElement.tagName);
  }

  function refresh() {
    if (busy()) return schedule();

    var url = window.location.href;
    var started = Date.now();
    load(url, { "X-SolidOps-Live": "1" }).then(function (answer) {
      if (url !== window.location.href || busy()) return schedule();

      document.title = answer.page.title;
      document.querySelectorAll(LIVE).forEach(function (region) { replaceRegion(region, answer.page); });
      setUp();
      // A slow database is not asked more often than it can answer.
      schedule(Math.max(seconds * 1000, (Date.now() - started) * 5));
    }).catch(function (error) {
      if (error.name !== "AbortError") schedule(seconds * 6000);
    });
  }

  var FOCUSABLE = "a, button, input, select, summary, [tabindex]";

  // What the server sent for each region, because the script changes the elements
  // afterwards. The token of a form is a new one in every answer.
  var sent = new WeakMap();

  function source(region) {
    return region.outerHTML.replace(/(name="authenticity_token" value=")[^"]*/g, "$1");
  }

  function remember(within) {
    within.querySelectorAll(LIVE).forEach(function (region) { sent.set(region, source(region)); });
  }

  function replaceRegion(region, page) {
    var next = region && page.getElementById(region.id);
    if (!next || source(next) === sent.get(region)) return;

    var index = Array.from(region.querySelectorAll(FOCUSABLE)).indexOf(document.activeElement);
    var open = Array.from(region.querySelectorAll("details")).map(function (details) { return details.open; });
    var scrolls = Array.from(region.querySelectorAll(".scroll, pre, .menus")).map(function (box) { return [box.scrollLeft, box.scrollTop]; });
    var focused = region === document.activeElement;
    var copy = document.importNode(next, true);

    region.replaceWith(copy);
    sent.set(copy, source(next));
    copy.querySelectorAll("details").forEach(function (details, position) { details.open = open[position] || false; });
    copy.querySelectorAll(".scroll, pre, .menus").forEach(function (box, position) {
      if (scrolls[position]) { box.scrollLeft = scrolls[position][0]; box.scrollTop = scrolls[position][1]; }
    });
    var target = focused ? copy : copy.querySelectorAll(FOCUSABLE)[index];
    if (target) target.focus({ preventScroll: true });
  }

  document.addEventListener("visibilitychange", function () { if (!document.hidden) schedule(200); });

  /* Charts: the numbers of a bar replace the caption while the pointer is on it */

  document.addEventListener("pointerover", function (event) {
    var figure = event.target.closest && event.target.closest(".chart");
    var bar = event.target.closest && event.target.closest("[data-about]");
    if (!figure) return;

    var caption = figure.querySelector("output");
    if (!caption.solidDefault) caption.solidDefault = Array.from(caption.childNodes);
    if (bar) caption.textContent = bar.dataset.about;
    else caption.replaceChildren.apply(caption, caption.solidDefault);
  });
  document.addEventListener("pointerout", function (event) {
    var figure = event.target.closest && event.target.closest(".chart");
    var caption = figure && !figure.contains(event.relatedTarget) && figure.querySelector("output");
    if (caption && caption.solidDefault) caption.replaceChildren.apply(caption, caption.solidDefault);
  });

  /* Tables */

  document.addEventListener("input", function (event) {
    var table = event.target.dataset.solidSearch && document.getElementById(event.target.dataset.solidSearch);
    if (!table) return;

    var term = event.target.value.toLowerCase();
    table.querySelectorAll("tbody tr").forEach(function (row) {
      row.hidden = term !== "" && row.textContent.toLowerCase().indexOf(term) === -1;
    });
  });

  // Sorts the rows on the current page. data-value wins over the visible text.
  function makeSortable() {
    document.querySelectorAll("th[data-sort]").forEach(function (header) {
      if (header.querySelector("button")) return;

      var button = document.createElement("button");
      button.type = "button";
      button.textContent = header.textContent;
      header.textContent = "";
      header.appendChild(button);
      button.addEventListener("click", function () { sortBy(header); });
    });
  }

  function sortBy(header) {
    var ascending = header.getAttribute("aria-sort") !== "ascending";
    var body = header.closest("table").tBodies[0];
    var numeric = header.dataset.sort === "num";
    var read = function (row) {
      var cell = row.cells[header.cellIndex];
      var value = cell.dataset.value || cell.textContent.trim();
      return numeric ? parseFloat(value.replace(/[^0-9.-]/g, "")) || 0 : value.toLowerCase();
    };

    header.parentNode.querySelectorAll("th").forEach(function (other) { other.removeAttribute("aria-sort"); });
    header.setAttribute("aria-sort", ascending ? "ascending" : "descending");

    Array.from(body.rows).sort(function (a, b) {
      var x = read(a), y = read(b);
      return (x < y ? -1 : x > y ? 1 : 0) * (ascending ? 1 : -1);
    }).forEach(function (row) { body.appendChild(row); });
  }

  remember(document);
  setUp();
  schedule();
  showCurrent();
})();
