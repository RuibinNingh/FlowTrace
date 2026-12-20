'use strict';

// The same native details are used with or without the dialog enhancement.
async function openAccountMenu(page) {
  await page.locator('.rail-foot summary:visible, #mobile .more > summary:visible').click();
}

async function signOut(page) {
  if (await page.locator('#sheet[open]').count()) {
    await page.locator('#sheet [data-close]').click();
  }
  await openAccountMenu(page);
  await page.getByRole('button', {name: '退出登录', exact: true}).click();
}

async function openRecord(page, row) {
  await row.locator(':scope > summary').click();
  const body = page.locator('#sheet[open] #sheet-slot');
  await body.waitFor();
  return body;
}

module.exports = {openAccountMenu, signOut, openRecord};
