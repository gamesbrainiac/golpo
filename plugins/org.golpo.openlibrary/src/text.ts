import type { MetadataCandidate, MetadataQuery } from '@golpo/plugin-sdk/entry-points';

/** The title and author lookup: the hand-over point of the ISBN path. REF-304 implements it. */
export async function lookupByText(_query: MetadataQuery): Promise<readonly MetadataCandidate[]> {
  throw new host.PluginError('plugin-fault', 'text lookup not implemented yet');
}
