import test from "node:test";
import assert from "node:assert/strict";
import handler, { cleanDocuments } from "../api/cleanup-receipts.js";

function mockClient(paths, failure) {
  const events = [];
  const client = {
    async rpc(name, args) {
      events.push([name, args.p_path]);
      return { data: paths.map(document_path => ({ document_path })) };
    },
    storage: {
      from(bucket) {
        return { async remove(files) {
          events.push([bucket, files]);
          return { error: failure };
        } };
      },
    },
    from(table) {
      return { delete: () => ({ eq: (key, flag) => ({
        in: (field, files) => {
          events.push([table, key, flag, field, files]);
          return { error: null };
        },
      }) }) };
    },
  };
  return { client, events };
}

test("A committed reservation cannot trigger a storage delete", async () => {
  const { client, events } = mockClient([]);
  await cleanDocuments(client, "booked.pdf");
  assert.deepEqual(events, [["claim_unused_documents", "booked.pdf"]]);
});

test("Only claimed paths are deleted, then removed from the queue", async () => {
  const files = ["receipt.pdf", "student.jpeg"];
  const { client, events } = mockClient(files);
  await cleanDocuments(client, null);
  assert.deepEqual(events, [
    ["claim_unused_documents", null],
    ["dekontlar", files],
    ["pending_reservation_documents", "deleting", true, "path", files],
  ]);
});

test("Failed storage removal leaves the queue intact for retry", async () => {
  const { client, events } = mockClient(["receipt.pdf"], new Error("offline"));
  await assert.rejects(cleanDocuments(client, "receipt.pdf"), /offline/);
  assert.equal(events.length, 2);
});

test("An unauthenticated request cannot run bulk cleanup", async () => {
  const res = { status: code => ({ end: () => code }) };
  assert.equal(await handler({ method: "GET", headers: {} }, res), 401);
  assert.equal(await handler({ method: "POST", body: { path: null } }, res), 400);
  assert.equal(await handler({ method: "POST", body: { path: "old.pdf" } }, res), 400);
});
