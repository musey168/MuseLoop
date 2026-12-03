import { after, test } from "node:test";
import { createServer } from "node:http";
const server = createServer((q,s)=>{s.end("{}")});
after(() => server.close());
await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
console.log("listening", server.address().port);
test("x", () => {});
