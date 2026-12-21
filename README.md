# GreenCurve

GreenCurve calculates DNA concentrations and dilutions from 96-well
PicoGreen assay fluorescence readings. It runs in a browser or as a macOS app.

## Use GreenCurve in your browser

[Open GreenCurve online](https://iagopinal.github.io/GreenCurve/). Choose an
Excel workbook or select **Try example**. The browser reads the workbook and
calculates the results on your device. Use **Save CSV** or **Save PDF** to
download the results.

## Get started with the Mac app

- Download and unzip the repository, then open `GreenCurve.app` in the main
  folder. The included build runs on Apple silicon Macs with macOS 14 or later.
  To build from source, install the Xcode Command Line Tools and run `make run`.
- Select **Open Workbook** and choose an `.xlsx` export from a **Tecan Spark
  running SparkControl V4.1**. The fluorescence readings should be on the
  **Result sheet** tab.

## Try the example

Open the [example workbook](data/greencurve_example.xlsx) with the default
replicate counts. It contains synthetic readings. You can also preview the
[example PDF report](data/greencurve_example_report.pdf) or inspect the
[example CSV](data/greencurve_example_dilutions.csv), both with fictional sample
names. When you open the workbook, GreenCurve saves a numbered PDF beside the
included report.

## Set up the plate

1. Set **Standard replicates** and **Sample replicates** to match your plate.
   The defaults are three standard replicates and two sample replicates.
2. Place one standard concentration per row, A–H, in the leftmost columns.
   The default concentrations are 0, 5, 10, 20, 30, 40, 50, and 60 ng/µL
   from top to bottom. Click a blue well to change its group's concentration.
3. Place each sample's replicates in adjacent wells within the same row, to
   the right of the standards. With the defaults, the pairs are 4–5, 6–7,
   8–9, and 10–11. Click a teal well to name its group. Press Return or click
   away to save each edit.

## Read and export results

The scatterplot shows the calibration and flags samples outside the standard
range. The results table shows stock and diluent volumes for **1, 2, and 3 nM**
at final volumes of **20 and 100 µL**. Volumes are rounded to 0.1 µL.
The app assumes **300 bp double-stranded DNA** for molarity. A dash indicates
that the stock is below the target concentration.

The Mac app saves a PDF next to the workbook when you open it and updates it
after valid edits. The PDF has separate sections for 20 and 100 µL, with the
scatterplot on the final page. Use **Save CSV** or **Save PDF** to save a copy
elsewhere.

## License

[MIT](LICENSE)
