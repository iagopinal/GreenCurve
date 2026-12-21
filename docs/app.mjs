import { analyze, columnCount, concentrations, conditions, dilution, makeCSV, plateLayout, rows,
  wellName } from "./assay.mjs";
import { readWorkbook } from "./xlsx.mjs";
import { drawCanvas, fitText } from "./plot.mjs";
import { makePDF } from "./pdf.mjs";

const byId = (id) => document.getElementById(id);
const plateView = byId("plate");
const plot = byId("plot");
const standardInput = byId("standards");
const replicateInput = byId("replicates");
const groupInput = byId("group-value");
const editor = byId("edit-group");
const hint = byId("plate-hint");
const status = byId("status");
const csvButton = byId("csv");
const pdfButton = byId("pdf");
let plate = null;
let workbook = "";
let layout;
let selection;
let result;
let points = [];
let loadId = 0;
let saving = false;
const standardValues = [...concentrations];
const names = new Map();

function message(text, error = false) {
  status.textContent = text;
  status.toggleAttribute("data-error", error);
}

function element(tag, text = "", css = "") {
  const node = document.createElement(tag);
  if (text) node.textContent = text;
  if (css) node.className = css;
  return node;
}

function renderPlate() {
  const fragment = document.createDocumentFragment();
  fragment.append(element("span", "", "edge"));
  for (let col = 1; col <= columnCount; col++) fragment.append(element("span", String(col), "edge"));
  const groups = Array.from(rows, () => []);
  if (layout) {
    layout.standards.forEach((group) => group.wells.forEach((col) => {
      groups[group.row][col] = { group, kind: "standard", block: 0 };
    }));
    layout.samples.forEach((group, index) => group.wells.forEach((col) => {
      groups[group.row][col] = { group, kind: "sample", block: Math.floor(index / rows.length) };
    }));
  }

  for (let row = 0; row < rows.length; row++) {
    fragment.append(element("span", rows[row], "edge"));
    for (let col = 0; col < columnCount; col++) {
      const address = wellName(row, col);
      const well = element("button", address, "well");
      well.type = "button";
      well.id = "well-" + address;
      const cell = groups[row][col];
      if (!cell) {
        well.disabled = true;
      } else {
        const standard = cell.kind === "standard";
        const value = standard ? String(standardValues[row]) : names.get(cell.group.name);
        const part = cell.group.wells.indexOf(col) + 1;
        well.dataset.kind = cell.kind;
        well.toggleAttribute("data-alternate", (row + cell.block) % 2 !== 0);
        well.setAttribute("aria-pressed", String(selection?.group.name === cell.group.name));
        const detail = address + ", " + (standard ? "standard " + value + " ng/µL" : value || "sample") +
          ", replicate " + part + " of " + cell.group.wells.length;
        well.title = detail;
        well.setAttribute("aria-label", detail);
        if (value) well.append(element("span", value, "value"));
        well.addEventListener("click", () => {
          selection = { ...cell, address };
          byId("value-label").textContent = cell.group.name + " " +
            (standard ? "concentration (ng/µL)" : "sample name");
          groupInput.type = standard ? "number" : "text";
          groupInput.min = standard ? "0" : "";
          groupInput.step = standard ? "any" : "";
          groupInput.value = value ?? "";
          editor.hidden = false;
          hint.textContent = "Press Enter or click away to apply the edit.";
          renderPlate();
          groupInput.focus();
          if (!standard) groupInput.select();
        });
      }
      fragment.append(well);
    }
  }
  plateView.replaceChildren(fragment);
}

function addTableHead() {
  const labels = element("tr");
  const parts = element("tr");
  for (const label of ["Sample", "Wells", "ng/µL", "nM"]) {
    const cell = element("th", label);
    cell.scope = "col";
    cell.rowSpan = 2;
    labels.append(cell);
  }
  for (const { target, volume } of conditions) {
    const group = element("th", target + " nM · " + volume + " µL");
    group.colSpan = 2;
    group.scope = "colgroup";
    labels.append(group);
    for (const [name, css] of [["Stock", "part-stock"], ["Diluent", "part-diluent"]]) {
      const cell = element("th", name, css);
      cell.scope = "col";
      parts.append(cell);
    }
  }
  const flag = element("th", "Status");
  flag.scope = "col";
  flag.rowSpan = 2;
  labels.append(flag);
  byId("table-head").append(labels, parts);
}

function renderResults() {
  const valid = Boolean(result);
  csvButton.disabled = !valid;
  pdfButton.disabled = !valid || saving;
  byId("chart-placeholder").hidden = valid;
  plot.hidden = !valid;
  byId("chart-legend").hidden = !valid;
  byId("fit").textContent = valid ? fitText(result) : "";
  byId("point-label").hidden = true;
  points = valid ? drawCanvas(plot, result) : [];
  const samples = valid ? [...result.complete, ...result.incomplete] : [];
  byId("table-scroll").hidden = samples.length === 0;
  byId("results-placeholder").hidden = samples.length !== 0;
  byId("results-placeholder").textContent = valid ? "No readings were found in the assigned sample wells." :
    "Results appear after the standards and sample readings are loaded.";
  const fragment = document.createDocumentFragment();
  for (const sample of samples) {
    const row = element("tr");
    const name = names.get(sample.group.name) ?? "";
    const nameCell = element("td", name, "sample-name");
    if (name) nameCell.title = name;
    const incomplete = sample.status === "Incomplete";
    row.append(nameCell, element("td", sample.group.name),
      element("td", incomplete ? "" : sample.mass.toFixed(3), "number"),
      element("td", incomplete ? "" : sample.molarity.toFixed(3), "number"));
    for (const { target, volume } of conditions) {
      const parts = incomplete ? ["", ""] : dilution(sample, target, volume) ?? ["—", "—"];
      for (const part of parts) {
        const cell = element("td", part, "number");
        if (part === "—") cell.title = "Stock below the target concentration";
        row.append(cell);
      }
    }
    row.append(element("td", sample.status, sample.status ? "flag" : ""));
    fragment.append(row);
  }
  byId("table-body").replaceChildren(fragment);
}

function calculate() {
  result = null;
  if (layout && plate) {
    try {
      result = analyze(plate, layout, standardValues, replicateInput.valueAsNumber);
      message(workbook + " · " + result.complete.length + " complete samples" +
        (result.incomplete.length ? " · " + result.incomplete.length + " incomplete groups" : ""));
    } catch (error) {
      message(error.message, true);
    }
  }
  renderResults();
}

function updateLayout() {
  const standards = standardInput.valueAsNumber;
  const replicates = replicateInput.valueAsNumber;
  standardInput.max = columnCount - (Number.isFinite(replicates) ? replicates : 1);
  replicateInput.max = columnCount - (Number.isFinite(standards) ? standards : 1);
  selection = undefined;
  editor.hidden = true;
  hint.textContent = "Select a blue well to edit its concentration or a teal well to name its sample.";
  try {
    layout = plateLayout(standards, replicates);
    if (!plate) message("Choose a workbook or try the synthetic example.");
  } catch (error) {
    layout = undefined;
    message(error.message, true);
  }
  renderPlate();
  calculate();
}

function commitEditor() {
  if (!selection) return;
  const { kind, group } = selection;
  if (kind === "standard") {
    const value = groupInput.valueAsNumber;
    if (!Number.isFinite(value) || value < 0) {
      hint.textContent = "Enter a numeric concentration of 0 ng/µL or more.";
      groupInput.value = standardValues[group.row];
      return;
    }
    standardValues[group.row] = value;
  } else {
    names.set(group.name, groupInput.value.trim());
  }
  renderPlate();
  calculate();
}

async function openWorkbook(read, filename, isExample = false) {
  const id = ++loadId;
  message("Reading " + filename + "…");
  plate = null;
  result = null;
  renderResults();
  try {
    const data = await read();
    if (id !== loadId) return;
    plate = readWorkbook(data);
    workbook = filename;
    names.clear();
    if (isExample) {
      standardInput.value = 3;
      replicateInput.value = 2;
      standardValues.splice(0, concentrations.length, ...concentrations);
      plateLayout(3, 2).samples.slice(0, 32).forEach((group, index) => {
        names.set(group.name, "Mock library " + String(index + 1).padStart(2, "0"));
      });
    }
    updateLayout();
  } catch (error) {
    if (id === loadId) message(error.message, true);
  }
}

function download(bytes, type, suffix) {
  const url = URL.createObjectURL(new Blob([bytes], { type }));
  const link = document.createElement("a");
  link.href = url;
  link.download = workbook.replace(/\.xlsx$/i, "") + suffix;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 2000);
}

byId("open").addEventListener("click", () => byId("file").click());
byId("file").addEventListener("change", (event) => {
  const file = event.target.files[0];
  if (file) openWorkbook(() => {
    if (file.size > 40 * 1024 * 1024) throw new Error("This workbook exceeds the 40 MB limit.");
    return file.arrayBuffer();
  }, file.name);
  event.target.value = "";
});
byId("example").addEventListener("click", () => openWorkbook(async () => {
  const response = await fetch("./assets/greencurve_example.xlsx");
  if (!response.ok) throw new Error("Could not load the example workbook.");
  return response.arrayBuffer();
}, "greencurve_example.xlsx", true));

for (const input of [standardInput, replicateInput]) input.addEventListener("input", updateLayout);
groupInput.addEventListener("change", commitEditor);
groupInput.addEventListener("keydown", (event) => {
  if (event.key === "Enter") {
    event.preventDefault();
    groupInput.blur();
  }
});
csvButton.addEventListener("click", () => {
  if (result) download(makeCSV(result, names), "text/csv;charset=utf-8", "_dilutions.csv");
});
pdfButton.addEventListener("click", async () => {
  if (!result || saving) return;
  const id = loadId;
  saving = true;
  pdfButton.disabled = true;
  pdfButton.textContent = "Creating PDF…";
  try {
    const bytes = await makePDF(workbook, result, new Map(names));
    if (id === loadId) download(bytes, "application/pdf", "_report.pdf");
  } catch {
    if (id === loadId) message("Could not create the PDF report.", true);
  } finally {
    saving = false;
    pdfButton.textContent = "Save PDF";
    pdfButton.disabled = !result;
  }
});

plot.addEventListener("pointermove", (event) => {
  const label = byId("point-label");
  const bounds = plot.getBoundingClientRect();
  const x = event.clientX - bounds.left;
  const y = event.clientY - bounds.top;
  let hit;
  let distance = 8;
  for (const point of points) {
    const gap = Math.hypot(point.px - x, point.py - y);
    if (gap <= distance) {
      hit = point;
      distance = gap;
    }
  }
  label.hidden = !hit;
  if (!hit) return;
  if (hit.standard) {
    label.textContent = "Standard: " + hit.standard.mass + " ng/µL · " + hit.standard.reading.toFixed(1) + " RFU";
  } else {
    const sample = hit.sample;
    label.textContent = (names.get(sample.group.name) || sample.group.name) + " · " +
      sample.mass.toFixed(3) + " ng/µL · " + sample.reading.toFixed(1) + " RFU";
  }
});
plot.addEventListener("pointerleave", () => { byId("point-label").hidden = true; });
new ResizeObserver(() => {
  if (result) points = drawCanvas(plot, result);
}).observe(plot);

addTableHead();
updateLayout();
