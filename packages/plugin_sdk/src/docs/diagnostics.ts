/** Problems found while building the docs, each printed as `<page>:<line>: <message>`. */
export class Diagnostics {
  private readonly items: string[] = [];

  add(page: string, line: number, message: string): void {
    this.items.push(`${page}:${line}: ${message}`);
  }

  get count(): number {
    return this.items.length;
  }

  get messages(): readonly string[] {
    return this.items;
  }
}
