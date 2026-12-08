import unittest
import tempfile
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch
import numpy as np
from backend import app as api

LABELS = ['angry', 'disgust', 'fear', 'happy', 'neutral', 'sad', 'surprise']

class SpeechInferenceTests(unittest.TestCase):
    def test_legacy_positional_convolution_restores_exactly(self):
        import torch
        from transformers import Wav2Vec2Config
        config = Wav2Vec2Config(
            hidden_size=16, num_hidden_layers=1, num_attention_heads=2,
            intermediate_size=32, conv_dim=(8, 8, 8),
            conv_stride=(2, 2, 2), conv_kernel=(3, 3, 3),
            num_conv_pos_embeddings=8, num_conv_pos_embedding_groups=2,
            mask_time_prob=0., final_dropout=0., hidden_dropout=0.,
            attention_dropout=0., feat_proj_dropout=0., layerdrop=0.,
            id2label=dict(enumerate(LABELS)),
            label2id={label: i for i, label in enumerate(LABELS)})
        model_class = api._build_wav2vec_class()
        original = model_class(config).eval()
        prefix = 'wav2vec2.encoder.pos_conv_embed.conv.'
        self.assertIn(prefix + 'parametrizations.weight.original0', original.state_dict())
        self.assertIn(prefix + 'parametrizations.weight.original1', original.state_dict())
        with torch.no_grad():
            original.wav2vec2.encoder.pos_conv_embed.conv.parametrizations.weight.original0.fill_(.73)
            original.wav2vec2.encoder.pos_conv_embed.conv.parametrizations.weight.original1.fill_(.12)
        legacy = dict(original.state_dict())
        legacy[prefix + 'weight_g'] = legacy.pop(prefix + 'parametrizations.weight.original0')
        legacy[prefix + 'weight_v'] = legacy.pop(prefix + 'parametrizations.weight.original1')
        with tempfile.TemporaryDirectory() as directory:
            original.save_pretrained(directory, state_dict=legacy, safe_serialization=False)
            with patch('huggingface_hub.hf_hub_download', return_value=str(Path(directory) / 'pytorch_model.bin')):
                converted = api._voice_checkpoint_state_dict()
            restored, info = model_class.from_pretrained(directory, state_dict=converted, output_loading_info=True)
        for field in ('missing_keys', 'unexpected_keys', 'mismatched_keys', 'error_msgs'):
            self.assertFalse(info.get(field), info)
        for name, expected in original.state_dict().items():
            torch.testing.assert_close(expected, restored.state_dict()[name], rtol=0, atol=0, msg=lambda message: f'{name}: {message}')
        values = torch.randn(1, 512)
        with torch.inference_mode():
            self.assertTrue(torch.allclose(original(values), restored.eval()(values), atol=1e-6))

    def test_missing_encoder_weights_are_rejected(self):
        model = Mock()
        model.config = SimpleNamespace(id2label=dict(enumerate(LABELS)))
        model_class = Mock()
        model_class.from_pretrained.return_value = (
            model, {'missing_keys': ['wav2vec2.encoder.pos_conv_embed.conv.weight_g']})
        with patch.object(api, '_wav2vec_model', None), \
             patch.object(api, '_wav2vec_feature_extractor', None), \
             patch.object(api, '_voice_checkpoint_state_dict', return_value={}), \
             patch.object(api, '_build_wav2vec_class', return_value=model_class), \
             patch('transformers.Wav2Vec2FeatureExtractor.from_pretrained'):
            with self.assertRaisesRegex(RuntimeError, 'complete model'):
                api._get_wav2vec()
            self.assertIsNone(api._wav2vec_model)

    def test_chunking_preserves_short_tail_and_returns_probabilities(self):
        import torch
        lengths = []
        def extract(audio, **kwargs):
            lengths.append(len(audio))
            self.assertEqual(kwargs['sampling_rate'], 16000)
            return SimpleNamespace(input_values=torch.tensor(audio).unsqueeze(0))
        model = Mock(return_value=torch.tensor([[0., 0., 0., 2., 0., 0., 0.]]))
        model.config = SimpleNamespace(id2label=dict(enumerate(LABELS)))
        with patch.object(api, '_get_wav2vec', return_value=(extract, model)):
            scores = api._predict_voice(np.full(int(12.5 * 16000), .1, dtype=np.float32))
        self.assertEqual(lengths, [96000, 104000])
        self.assertEqual(set(scores), set(LABELS))
        self.assertAlmostEqual(sum(scores.values()), 1, places=6)

    def test_missing_classifier_weights_are_rejected(self):
        model = Mock()
        model.config = SimpleNamespace(id2label=dict(enumerate(LABELS)))
        model_class = Mock()
        model_class.from_pretrained.return_value = (model, {'missing_keys': ['classifier.out_proj.weight']})
        with patch.object(api, '_wav2vec_model', None), \
             patch.object(api, '_wav2vec_feature_extractor', None), \
             patch.object(api, '_voice_checkpoint_state_dict', return_value={}), \
             patch.object(api, '_build_wav2vec_class', return_value=model_class), \
             patch('transformers.Wav2Vec2FeatureExtractor.from_pretrained'):
            with self.assertRaisesRegex(RuntimeError, 'classifier did not load'):
                api._get_wav2vec()
            self.assertIsNone(api._wav2vec_model)

    def test_wrong_label_contract_is_rejected(self):
        model = Mock()
        model.config = SimpleNamespace(id2label={0: 'unknown'})
        model_class = Mock()
        model_class.from_pretrained.return_value = (model, {})
        with patch.object(api, '_wav2vec_model', None), \
             patch.object(api, '_wav2vec_feature_extractor', None), \
             patch.object(api, '_voice_checkpoint_state_dict', return_value={}), \
             patch.object(api, '_build_wav2vec_class', return_value=model_class), \
             patch('transformers.Wav2Vec2FeatureExtractor.from_pretrained'):
            with self.assertRaisesRegex(RuntimeError, 'labels do not match'):
                api._get_wav2vec()

if __name__ == '__main__':
    unittest.main()
