export const rows = "ABCDEFGH";
export const columnCount = 12;
export const concentrations = [0, 5, 10, 20, 30, 40, 50, 60];
export const targets = [1, 2, 3];
export const volumes = [20, 100];
export const conditions = targets.flatMap((target) => volumes.map((volume) => ({ target, volume })));

export function wellName(row, col) {
  return rows[row] + (col + 1);
}

export function plateLayout(standardCount, sampleCount) {
  if (![standardCount, sampleCount].every((n) => Number.isInteger(n) && n > 0) ||
      standardCount + sampleCount > columnCount) {
    throw new Error("Enter positive replicate counts that fit within 12 plate columns.");
  }
  const group = (row, first, count) => {
    const wells = Array.from({ length: count }, (_, i) => first + i);
    const start = wellName(row, first);
    const name = count === 1 ? start : start + "–" + wellName(row, first + count - 1);
    return { row, wells, name };
  };
  const standards = concentrations.map((_, row) => group(row, 0, standardCount));
  const samples = [];
  for (let first = standardCount; first < columnCount; first += sampleCount) {
    for (let row = 0; row < rows.length; row++) {
      samples.push(group(row, first, Math.min(sampleCount, columnCount - first)));
    }
  }
  return { standards, samples };
}

function sum(values) {
  return values.reduce((total, value) => total + value, 0);
}

// Fit concentration as a function of fluorescence, as in the macOS app.
export function analyze(plate, layout, values, replicateCount) {
  const standards = layout.standards.map(({ row, wells }, i) => {
    const readings = wells.map((col) => {
      const reading = plate[row][col];
      if (!Number.isFinite(reading)) {
        throw new Error("Standard well " + wellName(row, col) + " needs a numeric reading.");
      }
      return reading;
    });
    return { reading: sum(readings) / readings.length, mass: values[i] };
  });

  const count = standards.length;
  const meanX = sum(standards.map(({ reading }) => reading / count));
  const meanY = sum(standards.map(({ mass }) => mass / count));
  let xx = 0;
  let xy = 0;
  let yy = 0;
  for (const { reading, mass } of standards) {
    const dx = reading - meanX;
    const dy = mass - meanY;
    xx += dx * dx;
    xy += dx * dy;
    yy += dy * dy;
  }
  if (xx <= 0 || xy <= 0 || ![xx, xy, yy].every(Number.isFinite)) {
    throw new Error("The standards must produce a finite, positive calibration slope.");
  }
  const slope = xy / xx;
  const intercept = meanY - slope * meanX;
  const r2 = (xy / Math.sqrt(xx) / Math.sqrt(yy)) ** 2;
  const range = standards.map(({ reading }) => reading);
  const low = Math.min(...range);
  const high = Math.max(...range);
  const complete = [];
  const incomplete = [];

  for (const group of layout.samples) {
    const readings = group.wells.map((col) => plate[group.row][col]);
    if (readings.every((value) => value === null)) continue;
    const total = sum(readings);
    const valid = readings.length === replicateCount && readings.every(Number.isFinite) &&
      Number.isFinite(total);
    const reading = total / replicateCount;
    const mass = intercept + slope * reading;
    const molarity = mass * (1_000_000 / (660 * 300));
    if (!valid || !Number.isFinite(molarity)) {
      incomplete.push({ group, status: "Incomplete" });
    } else {
      const status = reading < low ? "Below standards" : reading > high ? "Above standards" : "";
      complete.push({ group, reading, mass, molarity, status });
    }
  }
  return { slope, intercept, r2, standards, complete, incomplete };
}

export function dilution(sample, target, volume) {
  if (!Number.isFinite(sample.molarity) || sample.molarity < target) return null;
  const stockTenths = Math.round(10 * volume * target / sample.molarity);
  return [(stockTenths / 10).toFixed(1), ((10 * volume - stockTenths) / 10).toFixed(1)];
}

function quote(text) {
  return '"' + text.replaceAll('"', '""') + '"';
}

export function makeCSV(result, names) {
  const header = ["Sample", "Wells", "Mean RFU", "DNA ng/uL", "DNA nM"];
  for (const { target, volume } of conditions) {
    header.push(target + " nM " + volume + " uL stock (uL)",
      target + " nM " + volume + " uL diluent (uL)");
  }
  header.push("Status");
  const csv = [header.join(",")];
  for (const sample of [...result.complete, ...result.incomplete]) {
    const name = names.get(sample.group.name) ?? "";
    const safeName = /^\s*[=+@-]/.test(name) ? "'" + name : name;
    const row = [quote(safeName), quote(sample.group.name)];
    const incomplete = sample.status === "Incomplete";
    if (incomplete) {
      row.push(...Array(3 + conditions.length * 2).fill(""));
    } else {
      row.push(...[sample.reading, sample.mass, sample.molarity]
        .map((value) => String(Number(value.toPrecision(8)))));
      for (const { target, volume } of conditions) {
        row.push(...(dilution(sample, target, volume) ?? ["Stock too low", ""]));
      }
    }
    row.push(sample.status);
    csv.push(row.join(","));
  }
  return csv.join("\n") + "\n";
}
