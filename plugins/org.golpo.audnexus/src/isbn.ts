// The check digits of ISBN-10 and ISBN-13. The host does not check them, and a file can carry a wrong one.

/** The ISBN as an ISBN-13, or `undefined` when the text is not an ISBN with a correct check digit. */
export function isbn13(text: string | undefined): string | undefined {
  const s = (text ?? '').replace(/[-\s]/g, '').toUpperCase();
  const checkDigit = (twelve: string) => {
    let sum = 0;
    for (let i = 0; i < 12; i += 1) sum += Number(twelve[i]) * (i % 2 === 0 ? 1 : 3);
    return String((10 - (sum % 10)) % 10);
  };
  if (/^\d{13}$/.test(s)) return checkDigit(s) === s[12] ? s : undefined;
  if (!/^\d{9}[\dX]$/.test(s)) return undefined;
  let sum = 0;
  for (let i = 0; i < 10; i += 1) sum += (s[i] === 'X' ? 10 : Number(s[i])) * (10 - i);
  if (sum % 11 !== 0) return undefined;
  const twelve = `978${s.slice(0, 9)}`;
  return twelve + checkDigit(twelve);
}
