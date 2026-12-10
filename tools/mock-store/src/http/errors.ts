/** An error that becomes the response `{ "error": <code>, "message": <text> }` with this status. */
export class HttpError extends Error {
  readonly status: number;
  readonly code: string;
  readonly headers: Readonly<Record<string, string>>;

  constructor(status: number, code: string, message: string = code, headers: Record<string, string> = {}) {
    super(message);
    this.name = 'HttpError';
    this.status = status;
    this.code = code;
    this.headers = headers;
  }
}

export interface ErrorBody {
  error: string;
  message: string;
}

export function errorBody(code: string, message: string): ErrorBody {
  return { error: code, message };
}
