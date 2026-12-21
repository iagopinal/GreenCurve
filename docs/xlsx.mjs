import { unzipSync } from "./vendor/fflate.mjs";
import { columnCount, rows } from "./assay.mjs";

const workbookName = "xl/workbook.xml";
const relationshipName = "xl/_rels/workbook.xml.rels";
const sharedName = "xl/sharedStrings.xml";
const limit = 16 * 1024 * 1024;
const inputError = "Could not read the Excel workbook. Choose a readable .xlsx file.";

const children = (node, tag) => Array.from(node?.children ?? []).filter((child) => child.localName === tag);
const first = (node, tag) => children(node, tag)[0];
const descendants = (node, tag) => Array.from(node.getElementsByTagNameNS("*", tag));

function extract(bytes, wanted) {
  const included = new Set();
  return unzipSync(bytes, { filter: (entry) => {
    if (!wanted.has(entry.name)) return false;
    if (entry.originalSize > limit || included.has(entry.name)) throw new Error(inputError);
    included.add(entry.name);
    return true;
  } });
}

function xml(parts, path, message) {
  const part = parts[path];
  if (!part?.length || part.length > limit) throw new Error(message);
  const encoding = part[0] === 0xff && part[1] === 0xfe ? "utf-16le" :
    part[0] === 0xfe && part[1] === 0xff ? "utf-16be" : "utf-8";
  const source = new TextDecoder(encoding).decode(part);
  if (/<!DOCTYPE/i.test(source)) throw new Error(message);
  const doc = new DOMParser().parseFromString(source, "application/xml");
  if (descendants(doc, "parsererror").length) throw new Error(message);
  return doc;
}

function richText(node) {
  return (node ? Array.from(node.children) : []).map((child) => {
    if (child.localName === "t") return child.textContent;
    if (child.localName === "r") return first(child, "t")?.textContent ?? "";
    return "";
  }).join("").trim();
}

function cellValue(cell, strings) {
  const type = cell.getAttribute("t");
  const raw = first(cell, "v")?.textContent.trim() ?? "";
  if (type === "s") return /^\d+$/.test(raw) ? strings[Number(raw)] ?? "#INVALID" : "#INVALID";
  if (type === "inlineStr") return richText(first(cell, "is"));
  if (type === "b" || type === "e" || (!raw && first(cell, "f"))) return "#INVALID";
  return raw;
}

export function readWorkbook(buffer) {
  const bytes = new Uint8Array(buffer);
  if (!bytes.length || bytes.length > 40 * 1024 * 1024) throw new Error(inputError);
  let parts;
  try {
    parts = extract(bytes, new Set([workbookName, relationshipName, sharedName]));
  } catch {
    throw new Error(inputError);
  }
  const workbook = xml(parts, workbookName, inputError);
  const sheet = descendants(workbook, "sheet").find((item) => item.getAttribute("name") === "Result sheet");
  if (!sheet) throw new Error("The workbook must contain the SparkControl “Result sheet” tab.");
  const relId = Array.from(sheet.attributes).find((attribute) => attribute.localName === "id")?.value;
  const relations = xml(parts, relationshipName, "Could not locate the worksheet data.");
  const link = descendants(relations, "Relationship").find((item) => item.getAttribute("Id") === relId);
  const target = link?.getAttribute("Target") ?? "";
  const sheetName = target.startsWith("/") ? target.slice(1) : "xl/" + target;
  if (!/^xl\/worksheets\/[A-Za-z0-9_.-]+\.xml$/.test(sheetName)) {
    throw new Error("Could not locate the worksheet data.");
  }
  const worksheet = xml(extract(bytes, new Set([sheetName])), sheetName, "Could not read the worksheet data.");
  const strings = parts[sharedName] ?
    descendants(xml(parts, sharedName, inputError), "si").map(richText) : [];
  const sheetRows = children(descendants(worksheet, "sheetData")[0], "row");
  const values = new Map();
  for (const row of sheetRows) {
    for (const cell of children(row, "c")) {
      const address = cell.getAttribute("r");
      if (/^[A-M]\d+$/.test(address)) values.set(address, cellValue(cell, strings));
    }
  }

  const columnLabel = (col) => String.fromCharCode(66 + col);
  const headerRows = sheetRows.map((row) => Number(row.getAttribute("r"))).filter((row) =>
    Number.isInteger(row) && row > 0 && row <= 1_048_568 && values.get("A" + row) === "<>" &&
    Array.from({ length: columnCount }, (_, col) => values.get(columnLabel(col) + row) === String(col + 1))
      .every(Boolean));
  if (headerRows.length > 1) throw new Error("Multiple plate tables were found. Use a workbook with one measurement.");
  if (!headerRows.length) throw new Error("Could not find the SparkControl 96-well plate table.");
  return Array.from(rows, (label, row) => {
    const index = headerRows[0] + row + 1;
    if (values.get("A" + index) !== label) throw new Error("The plate rows must be labeled A through H.");
    return Array.from({ length: columnCount }, (_, col) => {
      const raw = values.get(columnLabel(col) + index);
      if (!raw) return null;
      return /^[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?$/i.test(raw) ? Number(raw) : NaN;
    });
  });
}
