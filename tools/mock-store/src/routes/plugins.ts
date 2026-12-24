import { createHash } from 'node:crypto';
import { lstatSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { HttpError } from '../http/errors.ts';
import type { RouteContext } from '../http/router.ts';
import { MAX_SERVED_BYTES, PACKAGE_FILE, PLUGIN_ID, regularFiles } from '../plugin-package.ts';
import type { RouteModule } from '../service.ts';

// Link installs of the reference plugin (task REF-413, add-reference-plugins D9/D10). DEVELOPMENT ONLY: the package
// is signed with a TEST ONLY development key, so the app shows it as unverified. There is no registry in v1.
//   GET|HEAD /plugins/org.golpo.mockstore.golpo        the packed archive
//   GET|HEAD /plugins/org.golpo.mockstore/<file>       the unpacked form (manifest.json, the bundle, signature)
// Files are read from the built folder (scripts/build-plugin.sh) on every request, so a rebuild needs no restart.
// A requested name is never turned into a path: it must equal the name of a regular file found by listing the
// folder, so `..`, encoded dots or slashes, absolute paths and symbolic links all answer 404.

const TYPES: Readonly<Record<string, string>> = {
  '.golpo': 'application/octet-stream',
  '.json': 'application/json',
  '.js': 'text/javascript; charset=utf-8',
  '.svg': 'image/svg+xml',
};

function contentType(name: string): string {
  const dot = name.lastIndexOf('.');
  return (dot > 0 ? TYPES[name.slice(dot)] : undefined) ?? 'application/octet-stream';
}

function serve({ req, res }: RouteContext, dir: string, name: string): void {
  if (!regularFiles(dir).includes(name)) {
    throw new HttpError(404, 'not-found', 'no such plugin file (is the package built? sh tools/mock-store/scripts/build-plugin.sh)');
  }
  const file = join(dir, name);
  let body: Buffer;
  try {
    if (lstatSync(file).size > MAX_SERVED_BYTES) throw new Error('too large');
    body = readFileSync(file);
  } catch {
    throw new HttpError(404, 'not-found', 'no such plugin file');
  }
  const etag = `"${createHash('sha256').update(body).digest('hex')}"`;
  const headers = {
    'content-type': contentType(name),
    'cache-control': 'no-cache',
    'x-content-type-options': 'nosniff',
    etag,
  };
  const match = req.headers['if-none-match'];
  if (match !== undefined && match.split(',').some((t) => t.trim() === etag || t.trim() === `W/${etag}` || t.trim() === '*')) {
    res.writeHead(304, headers);
    res.end();
    return;
  }
  res.writeHead(200, { ...headers, 'content-length': body.length });
  res.end(req.method === 'HEAD' ? undefined : body);
}

export const pluginRoutes: RouteModule = ({ config }) => {
  const archive = (ctx: RouteContext): void => serve(ctx, config.pluginDir, PACKAGE_FILE);
  const unpacked = (ctx: RouteContext): void => serve(ctx, join(config.pluginDir, PLUGIN_ID), ctx.params['file'] ?? '');
  return ['GET', 'HEAD'].flatMap((method) => [
    { method, path: `/plugins/${PACKAGE_FILE}`, handler: archive },
    { method, path: `/plugins/${PLUGIN_ID}/:file`, handler: unpacked },
  ]);
};
