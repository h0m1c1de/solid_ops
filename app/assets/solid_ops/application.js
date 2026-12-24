(function () {
  "use strict";

  document.addEventListener("submit", function (event) {
    var message = event.target.dataset.confirm;
    if (message && !window.confirm(message)) event.preventDefault();
  });

  document.querySelectorAll("[data-solid-search]").forEach(function (input) {
    var table = document.getElementById(input.dataset.solidSearch);
    if (!table) return;

    input.addEventListener("input", function () {
      var term = input.value.toLowerCase();
      table.querySelectorAll("tbody tr").forEach(function (row) {
        row.hidden = term !== "" && row.textContent.toLowerCase().indexOf(term) === -1;
      });
    });
  });

  // Sorts the rows on the current page. data-value wins over the visible text.
  document.querySelectorAll("th[data-sort]").forEach(function (header) {
    var button = document.createElement("button");
    button.type = "button";
    button.textContent = header.textContent;
    header.textContent = "";
    header.appendChild(button);

    button.addEventListener("click", function () {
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
    });
  });
})();
