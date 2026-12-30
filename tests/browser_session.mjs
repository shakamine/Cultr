import assert from 'node:assert/strict';
import { join } from 'node:path';
import { chromium, errors } from 'playwright';

export async function duplicatePlan(section) {
  await section.locator('.pv-more summary').click();
  await section.getByRole('button',{name:'Duplicate',exact:true}).click();
}

function browserZone(mode) {
  if (mode === 'forms' || mode === 'grid') return 'Asia/Tokyo';
  if (mode === 'plan-print') {
    const now = new Date();
    const day = timeZone => now.toLocaleDateString('sv-SE', {timeZone});
    const today = day(process.env.CULTR_TZ || 'America/New_York');
    return ['Pacific/Kiritimati', 'Pacific/Pago_Pago'].find(zone => day(zone) !== today);
  }
}

// Pages share browser preferences but have independent Shiny sessions.
async function openTab(context, url) {
  const page = await context.newPage();
  await page.goto(url);
  const evaluate = expression => page.evaluate(expression);
  async function until(expression, description) {
    try {
      const result = await page.waitForFunction(expression);
      await result.dispose();
    } catch (error) {
      if (error instanceof errors.TimeoutError)
        throw new Error('Timed out waiting for ' + description, {cause:error});
      throw error;
    }
  }
  const visible = selector => page.locator(selector).filter({visible:true}).first();
  const tap = selector => visible(selector).click();
  const press = (scope, name) => page.locator(scope).getByRole('button', {name, exact:true}).first().click();
  async function openGroup(label) {
    if (await page.locator('#group_page').isVisible()) await tap('#back_to_cultures');
    const inventory = page.locator('#current_table');
    await inventory.waitFor();
    const groups = inventory.locator('[data-culture-id]');
    const button = label ? groups.and(page.getByRole('button',{name:label,exact:true})).first() : groups.first();
    const id = await button.getAttribute('data-culture-id');
    await button.click();
    await page.locator(`#details .detail[data-group-id="${id}"]`).waitFor();
    await page.locator(`#history_page [data-history-id="${id}"]`).waitFor();
    return id;
  }
  async function click(id) {
    const button = page.locator('#' + id);
    await button.evaluate(el => {
      for (let menu = el.closest('details'); menu; menu = menu.parentElement.closest('details'))
        menu.open = true;
    });
    await button.click();
    if (id === 'back_to_cultures') await page.locator('#group_page').waitFor({state:'hidden'});
  }
  async function change(selector, value) {
    const field = visible(selector);
    if (await field.evaluate(el => el.tagName === 'SELECT')) await field.selectOption(value);
    else {
      await field.fill(value);
      await field.blur();
    }
  }
  async function set(selector, value) {
    await change(selector, value);
    assert.equal(await visible(selector).inputValue(), value, selector);
  }
  // The fixtures also set Shiny sliders and inputs on inactive tabs. A change
  // flushes Shiny's deferred text input before the next preview.
  async function fill(id, value) {
    await page.locator('#' + id).evaluate((el, value) => {
      if (el.matches('[role="radiogroup"]')) {
        Array.from(el.querySelectorAll('input[type="radio"]')).find(r => r.value === value).click();
        return;
      }
      el.value = value;
      for (const type of ['input', 'change']) el.dispatchEvent(new Event(type, {bubbles:true}));
    }, value);
  }
  async function save() {
    await click('preview');
    await click('commit');
    await page.locator('#shiny-modal').waitFor({state:'detached'});
  }
  async function screenshot(name) {
    if (process.env.CULTR_SCREENSHOTS)
      await page.screenshot({path:join(process.env.CULTR_SCREENSHOTS, name + '.png')});
  }
  return {page, openTab:() => openTab(context, url), openGroup, evaluate, until, tap, press, click, change, set, fill, save, screenshot};
}

export async function runBrowser(url, mode, exercise) {
  const browser = await chromium.launch(process.env.CULTR_CHROME
    ? {executablePath:process.env.CULTR_CHROME} : {channel:'chrome'});
  try {
    // Exercise the viewport meta tag as well as CSS breakpoints.
    const context = await browser.newContext({
      timezoneId:browserZone(mode), isMobile:['forms','compare','density','export'].includes(mode),
      hasTouch:mode==='input-validation'
    });
    context.setDefaultTimeout(20000);
    const trace = mode !== 'read-only' && process.env.CULTR_TRACES;
    if (trace) await context.tracing.start({screenshots:true, snapshots:true});
    try {
      await exercise(await openTab(context, url));
    } catch (error) {
      if (trace) {
        const path = join(trace, mode + '.zip');
        await context.tracing.stop({path});
        console.error('Playwright trace saved to ' + path);
      }
      throw error;
    } finally {
      await context.close();
    }
  } finally {
    await browser.close();
  }
}
