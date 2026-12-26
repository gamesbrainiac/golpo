import { hostJourney } from './host-journey.js';

// The companion text journey on the host (add-companion-texts 5.1, 5.2), shared by the scenarios of
// features/companion-texts/journey.feature and features/plugin-gutenberg/journey.feature: one run serves both.
export { JOURNEY_TIMEOUT_MS } from './host-journey.js';

export const { run: companionJourney, saw } = hostJourney('test/e2e/companion_text_journey_test.dart');
