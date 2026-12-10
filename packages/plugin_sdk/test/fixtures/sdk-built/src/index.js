// TEST ONLY sample plugin source, built by `golpo-plugin build` into ../plugin.js (REF-107).
import { definePlugin } from '@golpo/plugin-sdk';
import { describeBook, slug } from './books.js';

const CATALOGUE = [
  { id: 'dune', title: 'Dune', author: 'Frank Herbert' },
  { id: 'emma', title: 'Emma', author: 'Jane Austen' },
];

export default definePlugin({
  async search(query, page) {
    const text = (query?.text ?? '').toLowerCase();
    const items = CATALOGUE.filter((book) => book.title.toLowerCase().includes(text)).map((book) => ({
      id: book.id,
      title: book.title,
    }));
    return { items, nextPage: page ?? null };
  },

  async getDetails(id) {
    const book = CATALOGUE.find((candidate) => candidate.id === id);
    return { id, title: book?.title ?? slug(id), description: book ? describeBook(book) : 'Unknown book.' };
  },
});
