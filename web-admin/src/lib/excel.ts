type ExportSheet = {
  name: string;
  rows: Array<Record<string, unknown>>;
};

export async function exportWorkbook(filename: string, sheets: ExportSheet[]): Promise<void> {
  const ExcelMod = await import("exceljs");
  const ExcelJS = (ExcelMod as any).default ?? ExcelMod;
  const workbook = new ExcelJS.Workbook();
  workbook.creator = "SafeSolo TOC";
  workbook.created = new Date();

  for (const sheet of sheets) {
    const worksheet = workbook.addWorksheet(safeSheetName(sheet.name));
    const rows = Array.isArray(sheet.rows) ? sheet.rows : [];
    if (rows.length > 0) {
      const headers = Array.from(
        rows.reduce((set, row) => {
          Object.keys(row || {}).forEach((k) => set.add(k));
          return set;
        }, new Set<string>()),
      );
      worksheet.columns = headers.map((key) => ({
        header: key,
        key,
        width: Math.min(40, Math.max(14, key.length + 4)),
      }));
      for (const row of rows) {
        worksheet.addRow(row);
      }
    }
  }

  const buffer = await workbook.xlsx.writeBuffer();
  const blob = new Blob([buffer], {
    type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  });
  const url = URL.createObjectURL(blob);
  const anchor = document.createElement("a");
  anchor.href = url;
  anchor.download = filename.endsWith(".xlsx") ? filename : `${filename}.xlsx`;
  document.body.appendChild(anchor);
  anchor.click();
  document.body.removeChild(anchor);
  URL.revokeObjectURL(url);
}

function safeSheetName(value: string) {
  return value.replace(/[\\/*?:[\]]/g, " ").slice(0, 31) || "Sheet1";
}
