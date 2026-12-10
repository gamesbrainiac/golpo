import type { IncomingMessage, ServerResponse } from 'node:http';
import { HttpError } from './errors.ts';

export interface RouteContext {
  req: IncomingMessage;
  res: ServerResponse;
  url: URL;
  /** Values of `:name` segments of the route path, URL-decoded. */
  params: Record<string, string>;
}

export type Handler = (ctx: RouteContext) => void | Promise<void>;

export interface Route {
  method: string;
  /** Exact path, or segments starting with `:` that capture one path segment, e.g. `/v1/titles/:id`. */
  path: string;
  handler: Handler;
}

interface Compiled {
  method: string;
  segments: string[];
  handler: Handler;
}

function split(path: string): string[] {
  return path.split('/').filter((s) => s.length > 0);
}

export class Router {
  readonly #routes: Compiled[] = [];

  add(...routes: Route[]): this {
    for (const r of routes) this.#routes.push({ method: r.method.toUpperCase(), segments: split(r.path), handler: r.handler });
    return this;
  }

  /** Finds the handler and params, or throws 404 (no such path) or 405 (path exists, other methods). */
  match(method: string, pathname: string): { handler: Handler; params: Record<string, string> } {
    const parts = split(pathname);
    const allowed = new Set<string>();
    for (const route of this.#routes) {
      const params = matchSegments(route.segments, parts);
      if (!params) continue;
      if (route.method === method.toUpperCase()) return { handler: route.handler, params };
      allowed.add(route.method);
    }
    if (allowed.size > 0) {
      throw new HttpError(405, 'method-not-allowed', `${method} is not allowed here`, { allow: [...allowed].sort().join(', ') });
    }
    throw new HttpError(404, 'not-found', 'no such endpoint');
  }
}

function matchSegments(pattern: string[], parts: string[]): Record<string, string> | null {
  if (pattern.length !== parts.length) return null;
  const params: Record<string, string> = {};
  for (let i = 0; i < pattern.length; i++) {
    const p = pattern[i] as string;
    const part = parts[i] as string;
    if (p.startsWith(':')) {
      try {
        params[p.slice(1)] = decodeURIComponent(part);
      } catch {
        return null;
      }
    } else if (p !== part) {
      return null;
    }
  }
  return params;
}
