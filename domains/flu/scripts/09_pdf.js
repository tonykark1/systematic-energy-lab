// Print the self-contained HTML report to PDF with headless Chromium (Playwright).
// Usage (repo root): node domains/flu/scripts/09_pdf.js
const { chromium } = require('playwright');
const path = require('path');
(async () => {
  const html = path.resolve('domains/flu/reports/flu_report.html');
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1200, height: 1600 } });
  await page.goto('file://' + html, { waitUntil: 'networkidle' });
  await page.addStyleTag({ content: '#quarto-sidebar, nav#TOC, .quarto-title-banner nav {display:none !important} main{max-width:100% !important} body{max-width:100%}' });
  await page.emulateMedia({ media: 'print' });
  await page.pdf({ path: 'domains/flu/reports/flu_report.pdf', format: 'A4', printBackground: true,
    margin: { top: '14mm', bottom: '14mm', left: '12mm', right: '12mm' },
    displayHeaderFooter: true, headerTemplate: '<span></span>',
    footerTemplate: '<div style="font-size:7px;width:100%;text-align:center;color:#777">FluSight recalibration study — page <span class="pageNumber"></span> / <span class="totalPages"></span></div>' });
  await page.setViewportSize({ width: 1200, height: 1400 });
  await page.emulateMedia({ media: 'screen' });
  await page.screenshot({ path: process.env.SHOT || '/tmp/report_top.png', fullPage: false });
  await browser.close();
})();
