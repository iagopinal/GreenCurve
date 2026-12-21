export const plotColors = {
  ink: "#182c28", muted: "#4e665f", grid: "#dfe7e3",
  standard: "#286cba", sample: "#087f78", outside: "#bb541b"
};

function ticks(min, max, count) {
  const rough = (max - min) / count;
  if (!(rough > 0)) return [];
  const scale = 10 ** Math.floor(Math.log10(rough));
  const step = ([1, 2, 5, 10].find((multiple) => multiple >= rough / scale) ?? 10) * scale;
  const first = Math.ceil(min / step);
  const last = Math.floor(max / step);
  return Array.from({ length: Math.min(8, last - first + 1) }, (_, i) => (first + i) * step);
}

function number(value) {
  return Math.abs(value) >= 1e6 || (value !== 0 && Math.abs(value) < 0.01) ?
    value.toExponential(1) : String(Number(value.toPrecision(5)));
}

export function fitText(result) {
  return "ng/µL = " + Number(result.slope.toPrecision(5)) + " × RFU " +
    (result.intercept < 0 ? "− " : "+ ") + Number(Math.abs(result.intercept).toPrecision(5)) +
    "    R² = " + result.r2.toFixed(4);
}

// Both Canvas and PDF use the same coordinates, axes, fit, and series.
export function drawPlot(result, width, height, draw) {
  const { standards, complete, slope, intercept } = result;
  const colors = plotColors;
  const standardX = standards.map(({ reading }) => reading);
  const fitMin = Math.min(...standardX);
  const fitMax = Math.max(...standardX);
  const fit = (reading) => slope * reading + intercept;
  const all = [...standards, ...complete];
  const allY = all.map(({ mass }) => mass);
  let xMin = Math.min(...all.map(({ reading }) => reading));
  let xMax = Math.max(...all.map(({ reading }) => reading));
  let yMin = Math.min(0, fit(fitMin), ...allY);
  let yMax = Math.max(0, fit(fitMax), ...allY);
  const xPadding = (xMax - xMin) * 0.04;
  const yPadding = (yMax - yMin) * 0.07;
  xMin -= xPadding;
  xMax += xPadding;
  yMin -= yPadding;
  yMax += yPadding;

  const left = 53;
  const right = width - 23;
  const top = 29;
  const bottom = height - 47;
  const x = (value) => left + (value - xMin) * (right - left) / (xMax - xMin);
  const y = (value) => bottom - (value - yMin) * (bottom - top) / (yMax - yMin);
  draw.text("DNA concentration (ng/µL)", 11, 7, colors.ink, 11, "left");
  draw.text("Mean fluorescence (RFU)", (left + right) / 2, height - 16, colors.ink, 11, "center");
  for (const value of ticks(yMin, yMax, 5)) {
    const py = y(value);
    draw.line(left, py, right, py, colors.grid, 1);
    draw.text(number(value), left - 7, py - 5, colors.muted, 10, "right");
  }
  for (const value of ticks(xMin, xMax, width < 400 ? 4 : 5)) {
    const px = x(value);
    draw.line(px, bottom, px, bottom + 4, colors.muted, 1);
    draw.text(number(value), px, bottom + 8, colors.muted, 10, "center");
  }
  draw.line(left, top, left, bottom, colors.muted, 1);
  draw.line(left, bottom, right, bottom, colors.muted, 1);
  draw.line(x(fitMin), y(fit(fitMin)), x(fitMax), y(fit(fitMax)), colors.muted, 1.2);
  const points = [];
  for (const sample of complete) {
    const px = x(sample.reading);
    const py = y(sample.mass);
    draw.dot(px, py, 3.4, sample.status ? colors.outside : colors.sample);
    points.push({ px, py, sample });
  }
  for (const standard of standards) {
    const px = x(standard.reading);
    const py = y(standard.mass);
    draw.dot(px, py, 4.3, colors.standard);
    points.push({ px, py, standard });
  }
  return points;
}

export function drawCanvas(canvas, result) {
  const { width, height } = canvas.getBoundingClientRect();
  if (width < 180 || height < 130) return [];
  const ratio = window.devicePixelRatio || 1;
  canvas.width = Math.round(width * ratio);
  canvas.height = Math.round(height * ratio);
  const ctx = canvas.getContext("2d");
  ctx.scale(ratio, ratio);
  return drawPlot(result, width, height, {
    line(x1, y1, x2, y2, color, weight) {
      ctx.beginPath();
      ctx.moveTo(x1, y1);
      ctx.lineTo(x2, y2);
      ctx.strokeStyle = color;
      ctx.lineWidth = weight;
      ctx.stroke();
    },
    text(value, x, y, color, size, align) {
      ctx.font = size + "px system-ui, sans-serif";
      ctx.textAlign = align;
      ctx.textBaseline = "top";
      ctx.fillStyle = color;
      ctx.fillText(value, x, y);
    },
    dot(x, y, radius, color) {
      ctx.beginPath();
      ctx.arc(x, y, radius, 0, 2 * Math.PI);
      ctx.fillStyle = color;
      ctx.fill();
    }
  });
}
