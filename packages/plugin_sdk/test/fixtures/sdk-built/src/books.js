export const slug = (text) => String(text).trim().toLowerCase().replace(/[^a-z0-9]+/g, '-');

export function describeBook({ title, author }) {
  return `${title} by ${author}.`;
}
