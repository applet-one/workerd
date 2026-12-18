import { DurableObject } from 'cloudflare:workers';

export class Counter extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    ctx.storage.sql.exec(`
      CREATE TABLE IF NOT EXISTS counter (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        value INTEGER NOT NULL
      );
    `);
  }

  read() {
    const [row] = this.ctx.storage.sql.exec(
      'SELECT value FROM counter WHERE id = 1'
    );
    return row?.value ?? 0;
  }

  increment() {
    return this.ctx.storage.sql
      .exec(
        `
      INSERT INTO counter (id, value) VALUES (1, 1)
      ON CONFLICT (id) DO UPDATE SET value = value + 1
      RETURNING value;
    `
      )
      .one().value;
  }
}

export default {
  async fetch(request, env) {
    const { pathname } = new URL(request.url);
    if (pathname === '/healthz') {
      return new Response('ok');
    }
    if (pathname !== '/') {
      return new Response('Not found', { status: 404 });
    }
    if (request.method !== 'GET' && request.method !== 'POST') {
      return new Response('Method not allowed', {
        status: 405,
        headers: { Allow: 'GET, POST' },
      });
    }

    const counter = env.COUNTER.getByName('global');
    const value =
      request.method === 'POST'
        ? await counter.increment()
        : await counter.read();
    return Response.json(
      { value },
      { headers: { 'Cache-Control': 'no-store' } }
    );
  },
};
