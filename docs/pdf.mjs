import { dilution, targets, volumes } from "./assay.mjs";
import { drawPlot, fitText, plotColors } from "./plot.mjs";

const pageWidth = 612;
const pageHeight = 792;
const margin = 26;
const widths = [83, 53, 42, 40, 44, 44, 44, 44, 44, 44, 78];
const tableWidth = pageWidth - margin * 2;

export async function makePDF(source, result, names) {
  const { PDFDocument, StandardFonts, rgb } = globalThis.PDFLib;
  const doc = await PDFDocument.create();
  doc.setTitle("GreenCurve dilution report");
  const regular = await doc.embedFont(StandardFonts.Helvetica);
  const bold = await doc.embedFont(StandardFonts.HelveticaBold);
  const supported = new Set(regular.getCharacterSet());
  const colors = {
    ink: "#142a24", muted: "#48605a", rule: "#d0dcd6", header: "#e6eee9",
    stock: "#edf4fc", diluent: "#edf7f3", alternate: "#f5f8f6",
    stockAlt: "#e4eef9", diluentAlt: "#e2f2eb"
  };
  const rgbColor = (color) => rgb(...[1, 3, 5].map((index) =>
    parseInt(color.slice(index, index + 2), 16) / 255));

  // Standard PDF fonts keep ordinary text selectable. Rasterize only unsupported glyphs.
  const individualText = new Map();
  let canvas;
  const standardText = (value) => [...value].every((letter) => supported.has(letter.codePointAt(0)));
  const fontFor = (weight) => weight ? bold : regular;
  function measure(value, size, weight = false) {
    if (standardText(value)) return fontFor(weight).widthOfTextAtSize(value, size);
    canvas ??= document.createElement("canvas");
    const ctx = canvas.getContext("2d");
    ctx.font = (weight ? "bold " : "") + size + "px system-ui";
    return ctx.measureText(value).width;
  }

  async function text(page, value, x, top, size = 9, color = colors.ink, weight = false, align = "left") {
    if (!value) return;
    const width = measure(value, size, weight);
    const left = align === "center" ? x - width / 2 : align === "right" ? x - width : x;
    if (standardText(value)) {
      page.drawText(value, { x: left, y: pageHeight - top - size, size, font: fontFor(weight), color: rgbColor(color) });
    } else {
      const key = JSON.stringify([value, size, weight, color]);
      if (!individualText.has(key)) {
        const scale = 3;
        canvas.width = Math.max(1, Math.ceil((width + 1) * scale));
        canvas.height = Math.ceil(size * 1.35 * scale);
        const ctx = canvas.getContext("2d");
        ctx.scale(scale, scale);
        ctx.font = (weight ? "bold " : "") + size + "px system-ui";
        ctx.textBaseline = "top";
        ctx.fillStyle = color;
        ctx.fillText(value, 0, 0);
        individualText.set(key, await doc.embedPng(canvas.toDataURL("image/png")));
      }
      const image = individualText.get(key);
      page.drawImage(image, { x: left, y: pageHeight - top - image.height / 3,
        width: image.width / 3, height: image.height / 3 });
    }
  }

  function rect(page, x, top, width, height, color) {
    page.drawRectangle({ x, y: pageHeight - top - height, width, height, color: rgbColor(color) });
  }

  function line(page, x1, y1, x2, y2, color = colors.rule, thickness = 0.6) {
    page.drawLine({ start: { x: x1, y: pageHeight - y1 }, end: { x: x2, y: pageHeight - y2 },
      color: rgbColor(color), thickness });
  }

  function wrap(value, width, size, limit = 6) {
    if (!value) return [""];
    const lines = [];
    let current = "";
    for (const word of value.split(/\s+/)) {
      const next = current ? current + " " + word : word;
      if (measure(next, size) <= width) {
        current = next;
      } else {
        if (current) lines.push(current);
        current = "";
        for (const char of word) {
          if (current && measure(current + char, size) > width) {
            lines.push(current);
            current = "";
          }
          current += char;
        }
      }
    }
    if (current) lines.push(current);
    if (lines.length > limit) {
      lines.length = limit;
      while (measure(lines[limit - 1] + "…", size) > width) {
        lines[limit - 1] = lines[limit - 1].slice(0, -1);
      }
      lines[limit - 1] += "…";
    }
    return lines;
  }

  async function startPage() {
    const page = doc.addPage([pageWidth, pageHeight]);
    await text(page, "GreenCurve dilution report", margin, 24, 20, colors.ink, true);
    await text(page, wrap(source, tableWidth, 10, 1)[0], margin, 50, 10, colors.muted);
    await text(page, "Page " + doc.getPageCount(), pageWidth - margin, 758, 9, colors.muted, false, "right");
    return page;
  }

  async function header(page, top) {
    const headers = ["Sample name", "Wells", "ng/µL", "nM", "Stock", "Diluent",
      "Stock", "Diluent", "Stock", "Diluent", "Status"];
    rect(page, margin, top, tableWidth, 33, colors.header);
    let x = margin + widths.slice(0, 4).reduce((a, b) => a + b, 0);
    for (const target of targets) {
      await text(page, target + " nM", x + 44, top + 3, 9, colors.ink, true, "center");
      x += 88;
    }
    x = margin;
    for (const [i, value] of headers.entries()) {
      if (i >= 4 && i < 10) rect(page, x, top + 16, widths[i], 17, i % 2 ? colors.diluent : colors.stock);
      await text(page, value, x + 4, top + 19, 8.5, colors.ink, true);
      line(page, x, top + (i % 2 && i >= 4 && i < 10 ? 16 : 0), x, top + 33);
      x += widths[i];
    }
    line(page, margin, top + 33, margin + tableWidth, top + 33);
  }

  const samples = [...result.complete, ...result.incomplete];
  for (const volume of volumes) {
    let index = 0;
    let continuing = false;
    do {
      const page = await startPage();
      await text(page, volume.toFixed(1) + " µL dilutions" + (continuing ? " (continued)" : ""),
        margin, 79, 15, colors.ink, true);
      await text(page, result.complete.length + " complete, " + result.incomplete.length + " incomplete",
        pageWidth - margin, 84, 10, colors.muted, false, "right");
      await text(page, "Stock and diluent volumes are in µL. DNA length is 300 bp.", margin, 102, 9, colors.muted);
      await text(page, "A dash indicates stock below the dilution target.", margin, 114, 9, colors.muted);
      await header(page, 134);
      let top = 167;
      if (!samples.length) await text(page, "No sample readings were found in the assigned wells.", margin, top + 10);
      for (; index < samples.length; index++) {
        const sample = samples[index];
        const incomplete = sample.status === "Incomplete";
        const row = [names.get(sample.group.name) ?? "", sample.group.name,
          incomplete ? "" : Number(sample.mass.toPrecision(4)).toString(),
          incomplete ? "" : Number(sample.molarity.toPrecision(4)).toString()];
        for (const target of targets) {
          row.push(...(incomplete ? ["", ""] : dilution(sample, target, volume) ?? ["—", "—"]));
        }
        row.push(sample.status);
        const lines = row.map((entry, i) => wrap(entry, widths[i] - 8, 8.5));
        const rowHeight = Math.max(16, 5 + Math.max(...lines.map((cell) => cell.length)) * 11);
        if (top + rowHeight > 747) break;
        let x = margin;
        for (const [i, cell] of lines.entries()) {
          const isPart = i >= 4 && i < 10;
          const color = isPart ? i % 2 ? (index % 2 ? colors.diluentAlt : colors.diluent) :
            (index % 2 ? colors.stockAlt : colors.stock) : (index % 2 ? colors.alternate : "#ffffff");
          rect(page, x, top, widths[i], rowHeight, color);
          line(page, x, top, x, top + rowHeight);
          for (const [j, entry] of cell.entries()) {
            await text(page, entry, x + 4, top + 3 + 11 * j, 8.5);
          }
          x += widths[i];
        }
        top += rowHeight;
      }
      continuing = true;
    } while (index < samples.length);
  }

  const chart = await startPage();
  await text(chart, "Calibration scatterplot", margin, 80, 15, colors.ink, true);
  await text(chart, fitText(result).replace("−", "-"), margin, 108, 10, colors.muted);
  let legendX = margin + 3;
  for (const [name, color] of [["Standards", plotColors.standard], ["Samples", plotColors.sample],
    ["Outside standard range", plotColors.outside]]) {
    chart.drawCircle({ x: legendX, y: pageHeight - 137, size: 3.5, color: rgbColor(color) });
    await text(chart, name, legendX + 9, 132, 9);
    legendX += measure(name, 9) + 24;
  }
  const chartTop = 160;
  const labels = [];
  drawPlot(result, tableWidth, 365, {
    line: (x1, y1, x2, y2, color, weight) =>
      line(chart, margin + x1, chartTop + y1, margin + x2, chartTop + y2, color, weight),
    dot: (x, y, radius, color) => chart.drawCircle({
      x: margin + x, y: pageHeight - chartTop - y, size: radius, color: rgbColor(color)
    }),
    text: (value, x, y, color, size, align) => labels.push([value, margin + x, chartTop + y, size, color, false, align])
  });
  for (const label of labels) await text(chart, ...label);
  return doc.save();
}
