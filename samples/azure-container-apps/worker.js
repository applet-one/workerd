export default {
  fetch(request) {
    switch (new URL(request.url).pathname) {
      case '/':
        return Response.json({ message: 'Hello from workerd on Azure!' });
      case '/healthz':
        return new Response('ok');
      default:
        return new Response('Not found', { status: 404 });
    }
  },
};
