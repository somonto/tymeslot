/**
 * Tests for somonto_zurueck.js: where Back on the confirmation goes.
 */

import { describe, expect, test, vi } from 'vitest';
import {
  einbettendeHerkunft,
  erlaubtesZiel,
  installZurueck,
  takeZurueck,
  zurueckZiel,
} from '../somonto_zurueck';

const fakeHistory = () => ({ state: { live: true }, replaceState: vi.fn() });
const fakeStorage = () => {
  const daten = new Map();
  return { getItem: (k) => daten.get(k) ?? null, setItem: (k, v) => daten.set(k, v), daten };
};
const loc = (hash, search = '') => ({ hash, search, pathname: '/beratung/15-minuten' });

describe('erlaubtesZiel', () => {
  test('takes https on somonto.com and its subdomains', () => {
    expect(erlaubtesZiel('https://somonto.com/')).toBe('https://somonto.com/');
    expect(erlaubtesZiel('https://vorschau.somonto.com/kundenpreview/a/website/index.html'))
      .toBe('https://vorschau.somonto.com/kundenpreview/a/website/index.html');
  });

  test.each([
    'http://somonto.com/',
    'https://somonto.com.evil.example/',
    'https://evilsomonto.com/',
    'https://user:pw@somonto.com/',
    'https://somonto.com:8443/',
    'javascript:alert(1)',
    '//somonto.com/',
    '/relativ',
    '',
    null,
  ])('refuses %s', (raw) => {
    expect(erlaubtesZiel(raw)).toBeNull();
  });
});

describe('takeZurueck', () => {
  test('keeps a valid address and strips only its key', () => {
    const hist = fakeHistory();
    const storage = fakeStorage();
    const ziel = encodeURIComponent('https://vorschau.somonto.com/kundenpreview/x/website/index.html');

    expect(takeZurueck(loc(`#name=Ada&zurueck=${ziel}&email=a%40b.at`), hist, storage))
      .toBe('https://vorschau.somonto.com/kundenpreview/x/website/index.html');
    expect(hist.replaceState).toHaveBeenCalledWith(hist.state, '', '/beratung/15-minuten#name=Ada&email=a%40b.at');
    expect(storage.daten.get('somonto-zurueck')).toContain('vorschau.somonto.com');
  });

  test('keeps "schliessen"', () => {
    const storage = fakeStorage();
    expect(takeZurueck(loc('#zurueck=schliessen'), fakeHistory(), storage)).toBe('schliessen');
    expect(storage.daten.get('somonto-zurueck')).toBe('schliessen');
  });

  test('strips but does not keep a foreign address', () => {
    const hist = fakeHistory();
    const storage = fakeStorage();
    expect(takeZurueck(loc('#zurueck=https%3A%2F%2Fevil.example%2F'), hist, storage)).toBeNull();
    expect(hist.replaceState).toHaveBeenCalledWith(hist.state, '', '/beratung/15-minuten');
    expect(storage.daten.size).toBe(0);
  });

  test('leaves a fragment without the key alone', () => {
    const hist = fakeHistory();
    expect(takeZurueck(loc('#name=Ada'), hist, fakeStorage())).toBeNull();
    expect(hist.replaceState).not.toHaveBeenCalled();
  });
});

describe('einbettendeHerkunft', () => {
  test('reads parent-origin, then the referrer, our own only', () => {
    expect(einbettendeHerkunft(loc('', '?embed=1&parent-origin=https%3A%2F%2Fsomonto.com'), '')).toBe('https://somonto.com');
    expect(einbettendeHerkunft(loc(''), 'https://somonto.com/beratung')).toBe('https://somonto.com');
    expect(einbettendeHerkunft(loc('', '?parent-origin=https%3A%2F%2Fevil.example'), '')).toBeNull();
  });
});

describe('zurueckZiel', () => {
  test('closes on an internal page or when the link said so', () => {
    expect(zurueckZiel({ modus: 'schliessen' })).toEqual({ schliessen: true });
    expect(zurueckZiel({ modus: 'zurueck', gespeichert: 'schliessen' })).toEqual({ schliessen: true });
  });

  test('goes to the stored address', () => {
    expect(zurueckZiel({ modus: 'zurueck', gespeichert: 'https://vorschau.somonto.com/x', eingebettet: false }))
      .toEqual({ ziel: 'https://vorschau.somonto.com/x', oben: false });
  });

  test('embedded without one: the embedding site in the whole window', () => {
    expect(zurueckZiel({ modus: 'zurueck', eingebettet: true, herkunft: 'https://somonto.com' }))
      .toEqual({ ziel: 'https://somonto.com/', oben: true });
    expect(zurueckZiel({ modus: 'zurueck', eingebettet: true, herkunft: null }))
      .toEqual({ ziel: 'https://somonto.com/', oben: true });
  });

  test('otherwise the link keeps its own href', () => {
    expect(zurueckZiel({ modus: 'zurueck', gespeichert: 'https://evil.example/', eingebettet: false })).toBeNull();
  });
});

describe('installZurueck', () => {
  test('a window that will not close shows the hint', () => {
    vi.useFakeTimers();
    document.body.innerHTML =
      '<a href="https://somonto.com/" data-somonto-zurueck="schliessen">Schließen</a><p data-somonto-schliessen-hinweis hidden>x</p>';
    const win = {
      location: loc(''),
      history: fakeHistory(),
      self: 1,
      top: 1,
      closed: false,
      close: vi.fn(),
      setTimeout: (fn, ms) => setTimeout(fn, ms),
    };
    installZurueck(win, document);
    document.querySelector('a').click();
    expect(win.close).toHaveBeenCalled();
    vi.advanceTimersByTime(400);
    expect(document.querySelector('[data-somonto-schliessen-hinweis]').hidden).toBe(false);
    vi.useRealTimers();
  });
});
