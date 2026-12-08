import io
import unittest
from unittest.mock import patch
import numpy as np
import soundfile as sf
from backend.audio_explainability import explain_audio
from backend import app as api
from backend.tests import test_audio_features as fixtures

SR, tone = fixtures.SR, fixtures.tone


class OcclusionTests(unittest.TestCase):
    def test_effects_are_computed_and_target_is_frozen(self):
        audio = np.ones(SR * 2, dtype=np.float32)
        def predict(samples):
            score = float(samples.mean()) * .8
            return {'happy': score, 'sad': 1 - score}
        result = explain_audio(audio, predict, predict(audio), windows=2)
        self.assertEqual(result['target'], 'happy')
        self.assertEqual(result['intervals'][0]['start_seconds'], 0)
        self.assertEqual(result['intervals'][-1]['end_seconds'], 2)
        self.assertAlmostEqual(result['intervals'][0]['score_drop'], .4)
        np.testing.assert_array_equal(audio, np.ones(SR * 2))

    def test_negative_effects_are_not_fabricated_as_support(self):
        result = explain_audio(np.ones(SR * 2),
                               lambda _: {'happy': .9, 'sad': .1},
                               {'happy': .8, 'sad': .2})
        self.assertLess(result['intervals'][0]['score_drop'], 0)

    def test_constant_model_has_zero_effect(self):
        result = explain_audio(np.ones(SR * 35),
                               lambda _: {'neutral': .8, 'sad': .2},
                               {'neutral': .8, 'sad': .2})
        self.assertEqual(len(result['intervals']), 8)
        self.assertTrue(all(i['score_drop'] == 0 for i in result['intervals']))

    def test_invalid_inputs_and_distributions_are_rejected(self):
        for audio in [np.ones(SR // 2), np.ones(SR * 36), np.array([np.nan]), np.ones((2, SR))]:
            with self.assertRaises(ValueError):
                explain_audio(audio, lambda _: {}, {'happy': 1})
        for scores in [{'happy': float('nan')}, {'happy': 2}, {'sad': 1}]:
            with self.assertRaises(ValueError):
                explain_audio(np.ones(SR * 2), lambda _: scores, {'happy': 1})

    def test_original_chunk_policy_and_short_tail_preserved(self):
        audio = np.concatenate([tone(seconds=6), np.zeros(SR * 6), tone(seconds=1.5)])
        self.assertEqual(api._voice_chunks(audio), [(0, SR * 6), (SR * 12, len(audio))])
        self.assertEqual(api._voice_chunks(tone(seconds=6.5)), [(0, int(SR * 6.5))])

    def test_explanation_freezes_bounds_even_when_mask_creates_silence(self):
        audio = tone(seconds=2)
        seen = []
        def scores(samples, bounds, extractor, model, deadline=None, chunk_cache=None):
            seen.append(list(bounds))
            return {'happy': .8, 'sad': .2}
        with patch.object(api, '_get_wav2vec', return_value=(object(), object())), \
             patch.object(api, '_voice_scores', side_effect=scores):
            result = api._explain_voice(audio, {'happy': .8, 'sad': .2})
        self.assertEqual(len(seen), 3)  # baseline plus two one-second windows
        self.assertTrue(all(bounds == [(0, SR * 2)] for bounds in seen))
        self.assertEqual(result['target'], 'happy')

    def test_changed_explanation_baseline_fails_closed(self):
        with patch.object(api, '_get_wav2vec', return_value=(object(), object())), \
             patch.object(api, '_voice_scores', return_value={'sad': .8, 'happy': .2}):
            with self.assertRaises(RuntimeError):
                api._explain_voice(tone(), {'happy': .8, 'sad': .2})

    def test_unchanged_chunk_cache_matches_uncached_mask_prediction(self):
        import torch
        from types import SimpleNamespace
        class Model:
            config = SimpleNamespace(id2label={i: str(i) for i in range(7)})
            calls = 0
            def __call__(self, values):
                self.calls += 1
                return torch.tensor([[float(values.mean()), 0, 0, 0, 0, 0, 0]])
        def extractor(samples, **kwargs):
            return SimpleNamespace(input_values=torch.tensor(samples))
        audio = np.ones(SR * 12, dtype=np.float32)
        bounds = api._voice_chunks(audio)
        cache = {'entries': {}, 'model_chunk_evaluations': 0, 'reused_chunks': 0}
        model = Model()
        api._voice_scores(audio, bounds, extractor, model, chunk_cache=cache)
        masked = audio.copy()
        masked[:SR * 3] = 0
        cached = api._voice_scores(masked, bounds, extractor, model, chunk_cache=cache)
        self.assertEqual(model.calls, 3)  # two baseline, one affected chunk
        self.assertEqual(cache['reused_chunks'], 1)
        uncached = api._voice_scores(masked, bounds, extractor, Model())
        for label in cached:
            self.assertAlmostEqual(cached[label], uncached[label], places=7)
        np.testing.assert_array_equal(audio, np.ones(SR * 12))


class ExplanationEndpointTests(unittest.TestCase):
    # Reuse login setup, not test methods from the existing class.
    setUp = fixtures.EndpointTests.setUp
    def send(self, explain=True, only=False):
        audio = io.BytesIO()
        sf.write(audio, tone(), SR, format='WAV')
        audio.seek(0)
        return self.client.post('/voice/emotion', headers=self.headers,
            data={'audio': (audio, 'test.wav'), 'explain': '1' if explain else '0',
                  'explanation_only': '1' if only else '0'})

    def test_optional_failure_preserves_prediction_and_transcript(self):
        with patch.object(api, '_predict_voice', return_value={'happy': .8, 'sad': .2}), \
             patch.object(api, '_explain_voice', side_effect=RuntimeError('test')), \
             patch.object(api, '_transcribe_audio', return_value='hello'):
            result = self.send().json
        self.assertEqual(result['status'], 'accepted')
        self.assertEqual(result['transcript'], 'hello')
        self.assertEqual(result['explanation']['status'], 'server_error')

    def test_timeout_has_specific_status_and_stage_timings(self):
        with patch.object(api, '_predict_voice', return_value={'happy': .8, 'sad': .2}), \
             patch.object(api, '_explain_voice', side_effect=TimeoutError()), \
             patch.object(api, '_transcribe_audio', return_value='hello'):
            result = self.send().json
        self.assertEqual(result['explanation']['status'], 'processing_budget_exceeded')
        self.assertEqual(result['status'], 'accepted')
        self.assertEqual(result['transcript'], 'hello')
        self.assertEqual(result['api_version'], 'voice_diagnostics_v2')
        self.assertTrue(all(v >= 0 for v in result['timings_ms'].values()))
        self.assertTrue({'decode', 'voiceInference', 'audioExplanation', 'transcription', 'total'} <= result['timings_ms'].keys())

    def test_baseline_mismatch_is_distinct_from_server_error(self):
        with patch.object(api, '_predict_voice', return_value={'happy': .8, 'sad': .2}), \
             patch.object(api, '_explain_voice', side_effect=api.ExplanationBaselineMismatch()), \
             patch.object(api, '_transcribe_audio', return_value=''):
            result = self.send().json
        self.assertEqual(result['explanation']['status'], 'baseline_mismatch')

    def test_default_does_no_extra_inference(self):
        with patch.object(api, '_predict_voice', return_value={'happy': .8, 'sad': .2}), \
             patch.object(api, '_explain_voice') as explain, \
             patch.object(api, '_transcribe_audio', return_value=''):
            self.send(explain=False)
        explain.assert_not_called()

    def test_explanation_only_skips_stt_and_uncertain_skips_attribution(self):
        with patch.object(api, '_predict_voice', return_value={'happy': .52, 'sad': .48}), \
             patch.object(api, '_explain_voice') as explain, \
             patch.object(api, '_transcribe_audio') as stt:
            result = self.send(only=True).json
        explain.assert_not_called()
        stt.assert_not_called()
        self.assertEqual(result['explanation']['status'], 'not_eligible')

    def test_requested_attribution_is_returned(self):
        report = {'status': 'ready', 'target': 'happy', 'baseline_score': .8,
                  'intervals': [{'start_seconds': 0, 'end_seconds': 3, 'score_drop': .2}]}
        with patch.object(api, '_predict_voice', return_value={'happy': .8, 'sad': .2}), \
             patch.object(api, '_explain_voice', return_value=report), \
             patch.object(api, '_transcribe_audio', return_value=''):
            response = self.send()
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json['explanation'], report)

    def test_anonymous_explanation_is_rejected(self):
        with patch.object(api, '_explain_voice') as explain:
            response = self.client.post('/voice/emotion', data={'explain': '1'})
        self.assertEqual(response.status_code, 401)
        explain.assert_not_called()


if __name__ == '__main__':
    unittest.main()
