// Native forms, links and details remain usable without this enhancement.
(() => {
  'use strict';
  const root = document.documentElement;
  const scheme = matchMedia('(prefers-color-scheme: dark)');
  function theme(value) {
    root.toggleAttribute('data-dark', value === 'dark' || (!value && scheme.matches));
    for (const b of document.querySelectorAll('[data-theme]')) {
      b.setAttribute('aria-pressed', String(root.hasAttribute('data-dark')));
      b.title = root.hasAttribute('data-dark') ? '切换到浅色' : '切换到深色';
    }
  }
  let preference;
  try { preference = localStorage.getItem('flowtrace.admin.appearance'); } catch {}
  theme(preference);
  scheme.addEventListener('change', () => { if (!preference) theme(); });
  document.addEventListener('DOMContentLoaded', () => {
    theme(preference);
    const sheet = document.getElementById('sheet');
    const slot = document.getElementById('sheet-slot');
    const title = document.getElementById('sheet-title');
    const supported = sheet && typeof sheet.showModal === 'function';
    let restore;
    function open(heading, body, trigger) {
      if (!body || sheet.open) return;
      if (restore) restore();
      const container = body.parentElement;
      // Move the actual form, including its CSRF field. Never duplicate live forms.
      restore = () => {
        if (container) container.append(body);
        else body.remove();
        if (trigger && trigger.isConnected) trigger.focus({preventScroll:true});
      };
      slot.replaceChildren(body);
      title.textContent = heading;
      sheet.showModal();
      title.focus({preventScroll:true});
      sheet.scrollTop = 0;
    }
    function newInvite(trigger) {
      const template = document.querySelector('#quick-invite');
      const target = document.querySelector('#new');
      if (template && supported) {
        open('生成邀请码',template.content.firstElementChild.cloneNode(true),trigger);
      } else if (target) {
        if (supported) open(target.dataset.sheet,target.querySelector('.sheet-body'),trigger);
        else target.open = true;
      } else return false;
      return true;
    }
    if (supported) {
      sheet.addEventListener('close', () => {
        if (sheet.open) return;
        if (restore) restore();
        restore = null;
      });
      sheet.addEventListener('click', event => {
        if (event.target !== sheet) return;
        const rect = sheet.getBoundingClientRect();
        if (event.clientX < rect.left || event.clientX > rect.right ||
          event.clientY < rect.top || event.clientY > rect.bottom) sheet.close();
      });
    }
    const toggleDays = input => {
      const form = input.form;
      const n = input.valueAsNumber;
      form.querySelectorAll('[data-days]').forEach(b =>
        b.setAttribute('aria-pressed', String(Number(b.dataset.days) === n)));
      form.querySelector('[data-expiry]').textContent = input.validity.valid ?
        '从生成时起 ' + n + ' 天内有效' : '请输入 1 至 30 之间的整数。';
    };
    async function copyCode(){
      const source = document.querySelector('[data-testid="invite-token"]');
      const status = document.querySelector('[data-copy-status]');
      if (!source?.textContent) return;
      try {
        await navigator.clipboard.writeText(source.textContent);
        status.textContent = '邀请码已复制。请只发给受邀人。';
      } catch {
        const range = document.createRange();
        range.selectNodeContents(source);
        const selection = window.getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        status.textContent = '已选中邀请码，请长按复制或使用复制快捷键。';
      }
    }
    document.addEventListener('click',event => {
      const control = event.target.closest('summary, button, a');
      if (!control || event.defaultPrevented || event.metaKey || event.ctrlKey ||
          event.shiftKey || event.altKey || event.button !== 0) return;
      if (control.hasAttribute('data-theme')) {
        preference = root.hasAttribute('data-dark') ? 'light' : 'dark';
        theme(preference);
        try {localStorage.setItem('flowtrace.admin.appearance', preference);} catch {}
      } else if (control.hasAttribute('data-close')) {
        sheet.close();
      } else if (control.hasAttribute('data-create') && newInvite(control)) {
        event.preventDefault();
      } else if (supported && control.matches('details[data-sheet] > summary')) {
        const details = control.parentElement;
        const body = details.querySelector(':scope > .sheet-body');
        if (!body) return;
        event.preventDefault();
        open(details.dataset.sheet, body, control);
      } else if (control.hasAttribute('data-days')) {
        const input = control.form.elements.days;
        input.value = control.dataset.days;
        toggleDays(input);
      } else if (control.hasAttribute('data-copy')) {
        copyCode();
      } else if (control.hasAttribute('data-invite-filter')) {
        const filter = control.dataset.inviteFilter;
        let matches = 0;
        document.querySelectorAll('[data-invite-filter]').forEach(b =>
          b.setAttribute('aria-pressed',String(b === control)));
        for (const el of document.querySelectorAll('[data-state]')) {
          el.hidden = filter !== '全部' && filter !== el.dataset.state;
          if (!el.hidden) matches++;
        }
        document.querySelector('[data-no-results]').hidden = !!matches;
      }
    });
    document.addEventListener('input',e => {
      if(e.target.matches('.invite-form [name=days]')) toggleDays(e.target);
    });
    document.addEventListener('change',e => {
      if(e.target.matches('[data-submit]')) e.target.form.requestSubmit();
    });
    document.addEventListener('submit',e => {
      if (!e.target.matches('[data-once]')) return;
      if (e.target.hasAttribute('aria-busy')) {e.preventDefault();return;}
      e.target.setAttribute('aria-busy','true');
    });
    window.addEventListener('pageshow',() => {
      document.querySelectorAll('[data-once]').forEach(f=>f.removeAttribute('aria-busy'));
      if (document.getElementById('issued') && !document.querySelector('[data-testid="invite-token"]')?.textContent) {
        location.replace('/admin/invites');
      }
    });
    window.addEventListener('pagehide',() => {
      const code = document.querySelector('[data-testid="invite-token"]');
      if(code) code.replaceChildren();
      if(sheet?.open) sheet.close();
    });
    root.classList.add('enhanced-ui');
    if(location.hash==='#new') {
      const opener = document.querySelector('#new summary');
      newInvite(opener?.getClientRects().length ? opener : document.querySelector('#mobile .plus'));
      history.replaceState(null,'',location.pathname + location.search);
    }
    if(location.hash==='#search') document.querySelector('#search')?.focus();
  });
})();
