import io
import os
import unittest
from unittest.mock import patch
import numpy as np
import soundfile as sf
from backend.audio_features import compute_acoustic_features
from backend import app as api
from backend import firebase_auth_guard as guard

SR = 16000
def tone(hz=160, seconds=3, level=.15):
    time = np.arange(int(SR * seconds)) / SR
    return (level * np.sin(2 * np.pi * hz * time)).astype(np.float32)

class AcousticTests(unittest.TestCase):
    def test_duration_limit_accepts_35_and_rejects_over_35(self):
        for duration, blocked in [(35, False), (35.001, True)]:
            result = compute_acoustic_features(np.zeros(round(SR * duration), dtype=np.float32))
            self.assertEqual(any('thirty-five' in reason for reason in result['quality_blockers']), blocked)

    def test_pitch_changes_with_frequency(self):
        low = compute_acoustic_features(tone(120))
        high = compute_acoustic_features(tone(240))
        self.assertAlmostEqual(low['pitch_hz'], 120, delta=5)
        self.assertAlmostEqual(high['pitch_hz'], 240, delta=5)
        self.assertTrue(low['quality_usable'])

    def test_pitch_variation_is_measured(self):
        t = np.arange(SR * 3) / SR
        varying = .15 * np.sin(2 * np.pi * (120 * t + 20 * t ** 2))
        steady = compute_acoustic_features(tone())
        changed = compute_acoustic_features(varying)
        self.assertGreater(changed['pitch_variation_semitones'], steady['pitch_variation_semitones'] + 3)

    def test_silence_has_no_fake_pitch_or_speed(self):
        result = compute_acoustic_features(np.zeros(SR * 3, dtype=np.float32))
        self.assertFalse(result['quality_usable'])
        self.assertIsNone(result['pitch_hz'])
        self.assertIsNone(result['speech_rate_wpm'])
        self.assertIsNone(result['speech_rate_norm'])

    def test_speed_requires_transcript(self):
        result = compute_acoustic_features(tone(), transcript='one two three four five six')
        self.assertEqual(result['speech_rate_wpm'], 120)

    def test_interior_pause_excludes_leading_and_trailing_silence(self):
        silence = np.zeros(SR // 2, dtype=np.float32)
        clip = np.concatenate([silence, tone(seconds=1), silence, tone(seconds=1), silence])
        result = compute_acoustic_features(clip)
        self.assertEqual(result['pause_count'], 1)

    def test_quiet_clipped_short_and_invalid_inputs(self):
        self.assertFalse(compute_acoustic_features(tone(level=.0001))['quality_usable'])
        self.assertFalse(compute_acoustic_features(tone(seconds=.5))['quality_usable'])
        self.assertFalse(compute_acoustic_features(np.clip(tone(level=2), -1, 1))['quality_usable'])
        for samples in [np.array([]), np.array([np.nan]), np.ones((2, 4))]:
            with self.assertRaises(ValueError): compute_acoustic_features(samples)

    def test_noise_is_not_a_confident_pitch_measurement(self):
        noise = np.random.default_rng(42).normal(0, .1, SR * 3).astype(np.float32)
        result = compute_acoustic_features(noise)
        self.assertFalse(result['quality_usable'])

class EndpointTests(unittest.TestCase):
    def setUp(self):
        # Exercise the real login guard independently of the host's environment.
        # Only token verification is mocked; production authentication is unchanged.
        environment = patch.dict(os.environ, EMOTRACK_REQUIRE_AUTH='1', FIREBASE_PROJECT_ID='emotrack-fyp')
        environment.start()
        self.addCleanup(environment.stop)
        verification = patch.object(guard, 'verify_firebase_token', return_value={'sub': 'test-user'})
        self.verify_token = verification.start()
        self.addCleanup(verification.stop)
        self.headers = {'Authorization': 'Bearer unit-test-token'}
        self.client = api.app.test_client()
    def request(self, samples):
        data = io.BytesIO()
        sf.write(data, samples, SR, format='WAV')
        data.seek(0)
        return self.client.post('/voice/emotion', data={'audio': (data, 'test.wav')}, headers=self.headers)
    def test_missing_audio(self):
        self.assertEqual(self.client.post('/voice/emotion', headers=self.headers).status_code, 400)
        self.verify_token.assert_called_once_with('unit-test-token', 'emotrack-fyp')
    def test_missing_login_is_rejected_before_audio_analysis(self):
        with patch.object(api, '_predict_voice') as model:
            response = self.client.post('/voice/emotion')
        self.assertEqual(response.status_code, 401)
        self.verify_token.assert_not_called()
        model.assert_not_called()
    def test_uploaded_35_second_audio_is_not_truncated(self):
        features = {'warnings': [], 'quality_usable': True, 'duration_seconds': 35}
        with patch.object(api, '_compute_acoustic_features', return_value=features) as observations, \
             patch.object(api, '_predict_voice', return_value={'happy': .8, 'sad': .2}) as model, \
             patch.object(api, '_transcribe_audio', return_value='one two three'):
            response = self.request(tone(seconds=35))
        self.assertEqual(response.status_code, 200)
        self.assertEqual(observations.call_args.args[0].size, SR * 35)
        self.assertEqual(model.call_args.args[0].size, SR * 35)
        self.assertEqual(response.json['acoustic_features']['duration_seconds'], 35)
    def test_silence_does_not_call_the_model(self):
        with patch.object(api, '_predict_voice') as model:
            response = self.request(np.zeros(SR * 3, dtype=np.float32))
        model.assert_not_called()
        self.assertEqual(response.json['status'], 'poor_quality')
        self.assertEqual(response.json['all_scores'], {})
    def test_accepted_and_uncertain_outputs(self):
        for scores, status in [({'happy':.8, 'sad':.2}, 'accepted'), ({'happy':.52, 'sad':.48}, 'uncertain')]:
            with patch.object(api, '_predict_voice', return_value=scores), patch.object(api, '_transcribe_audio', return_value='one two three'):
                response = self.request(tone())
            self.assertEqual(response.status_code, 200)
            self.assertEqual(response.json['status'], status)
            self.assertEqual(response.json['acoustic_features']['speech_rate_wpm'], 60)
    def test_model_failure_preserves_observations_without_emotion(self):
        with patch.object(api, '_predict_voice', side_effect=RuntimeError('test failure')), patch.object(api, '_transcribe_audio', return_value=''):
            response = self.request(tone())
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json['status'], 'unavailable')
        self.assertEqual(response.json['all_scores'], {})
        self.assertGreater(response.json['acoustic_features']['pitch_hz'], 0)

if __name__ == '__main__':
    unittest.main()
