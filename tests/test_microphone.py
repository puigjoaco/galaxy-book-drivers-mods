#!/usr/bin/python3
# SPDX-License-Identifier: GPL-2.0-only
import contextlib
import importlib.machinery
import importlib.util
import pathlib
import unittest
from unittest.mock import Mock, patch

ROOT = pathlib.Path(__file__).resolve().parents[1]
loader = importlib.machinery.SourceFileLoader('microphone', str(ROOT / 'bin/galaxybook-microphone'))
spec = importlib.util.spec_from_loader(loader.name, loader)
mic = importlib.util.module_from_spec(spec)
loader.exec_module(mic)


def sources(raw_mute=False, voice_mute=False, headset=False):
    return [
        {'name': mic.RAW, 'mute': raw_mute},
        {'name': mic.VOICE, 'mute': voice_mute},
        {'name': mic.HEADSET, 'mute': False, 'ports': [
            {'availability': 'available' if headset else 'not available'}]},
    ]


class MicrophoneTests(unittest.TestCase):
    def setUp(self):
        self.policy = mic.Policy()
        self.calls = []

    def reconcile(self, state, default=mic.VOICE):
        self.calls.clear()
        self.policy.reconcile(state, default, lambda *args: self.calls.append(args))
        return self.calls

    def run_subscription_failure(self, failure, stop_when=None):
        handlers = {}
        subscriber = Mock()
        subscriber.poll.return_value = None
        module = Mock()
        module.poll.return_value = None
        selector = Mock()
        selector.select.return_value = [(None, None)]

        def stop():
            handlers[mic.signal.SIGTERM](None, None)

        def query(*args):
            if args == ('-f', 'json', 'list', 'sources'):
                if failure == 'query':
                    if stop_when == 'failure':
                        stop()
                    raise mic.subprocess.CalledProcessError(1, 'pactl')
                if failure == 'disconnected':
                    subscriber.poll.return_value = 1
                    if stop_when == 'failure':
                        stop()
                return mic.json.dumps(sources())
            return mic.VOICE if args == ('get-default-source',) else ''

        def read(_fd, _size):
            if stop_when == 'failure':
                stop()
            return b''

        def grace(_seconds):
            if stop_when == 'grace':
                stop()

        with contextlib.ExitStack() as stack:
            for target, name, kwargs in [
                (mic, 'pactl', {'side_effect': query}),
                (mic, 'configured_source', {'return_value': None}),
                (mic.ARGS.__class__, 'read_text', {'return_value': '{}'}),
                (mic.subprocess, 'Popen', {'side_effect': [subscriber, module]}),
                (mic.selectors, 'DefaultSelector', {'return_value': selector}),
                (mic.os, 'read', {'side_effect': read}),
                (mic.time, 'sleep', {'side_effect': grace}),
                (mic.signal, 'signal', {'side_effect': lambda sig, fn: handlers.update({sig: fn})}),
            ]:
                stack.enter_context(patch.object(target, name, **kwargs))
            try:
                mic.main()
            finally:
                # Both normal stop and failure must still release the child.
                if failure != 'disconnected':
                    subscriber.terminate.assert_called_once()

    def test_subscription_close_during_stop_is_clean(self):
        self.run_subscription_failure('closed', stop_when='failure')

    def test_stop_signal_after_subscription_failure_is_clean(self):
        for failure in ('closed', 'disconnected', 'query'):
            with self.subTest(failure=failure):
                self.run_subscription_failure(failure, stop_when='grace')

    def test_audio_server_query_failure_during_stop_is_clean(self):
        self.run_subscription_failure('query', stop_when='failure')

    def test_unexpected_subscription_failure_still_raises(self):
        for failure in ('closed', 'disconnected'):
            with self.subTest(failure=failure):
                with self.assertRaisesRegex(RuntimeError, 'PulseAudio event subscription'):
                    self.run_subscription_failure(failure)

    def test_unexpected_audio_server_query_failure_still_raises(self):
        with self.assertRaises(mic.subprocess.CalledProcessError):
            self.run_subscription_failure('query')

    def test_client_query_events_do_not_trigger_more_snapshots(self):
        handlers = {}
        reads = []
        calls = []

        def query(*args):
            calls.append(args)
            if args == ('-f', 'json', 'list', 'sources'):
                return mic.json.dumps(sources())
            return mic.VOICE if args == ('get-default-source',) else ''

        def read(_fd, _size):
            reads.append(True)
            if len(reads) == 3:
                handlers[mic.signal.SIGTERM](None, None)
            return b"Event 'new' on client #123\n"

        process = Mock()
        process.poll.return_value = None
        selector = Mock()
        selector.select.return_value = [(None, None)]
        with patch.object(mic, 'pactl', side_effect=query), \
                patch.object(mic, 'configured_source', return_value=None), \
                patch.object(mic.ARGS.__class__, 'read_text', return_value='{}'), \
                patch.object(mic.subprocess, 'Popen', return_value=process), \
                patch.object(mic.selectors, 'DefaultSelector', return_value=selector), \
                patch.object(mic.os, 'read', side_effect=read), \
                patch.object(mic.signal, 'signal', side_effect=lambda sig, fn: handlers.update({sig: fn})):
            mic.main()
        self.assertEqual(3, len(reads))
        self.assertEqual(1, calls.count(('-f', 'json', 'list', 'sources')))

    def test_audio_commands_use_stable_locale_on_translated_desktops(self):
        with patch.object(mic.subprocess, 'check_output', return_value='source\n') as command:
            self.assertEqual('source', mic.pactl('get-default-source'))
            env = command.call_args.kwargs['env']
            self.assertEqual('C.UTF-8', env['LC_ALL'])
            self.assertEqual('C', env['LANGUAGE'])

    def test_start_muted_inherits_hardware_state(self):
        self.assertEqual([('set-source-mute', mic.VOICE, '1')],
                         self.reconcile(sources(raw_mute=True)))
        self.assertEqual([], self.reconcile(sources(True, True)))

    def test_desktop_mute_and_unmute_reach_hardware(self):
        self.reconcile(sources())
        self.assertEqual([('set-source-mute', mic.RAW, '1')],
                         self.reconcile(sources(voice_mute=True)))
        self.assertEqual([('set-source-mute', mic.RAW, '0')],
                         self.reconcile(sources(raw_mute=True)))

    def test_hardware_mute_and_unmute_reach_virtual_source(self):
        self.reconcile(sources())
        self.assertEqual([('set-source-mute', mic.VOICE, '1')],
                         self.reconcile(sources(raw_mute=True)))
        self.assertEqual([('set-source-mute', mic.VOICE, '0')],
                         self.reconcile(sources(voice_mute=True)))

    def test_unplug_and_replug_reset_mute_snapshot(self):
        self.reconcile(sources(True, True))
        self.reconcile([])
        self.assertEqual([], self.reconcile(sources()))

    def test_default_migrates_only_builtin_inputs(self):
        self.assertEqual([('set-default-source', mic.VOICE)],
                         self.reconcile(sources(), mic.RAW))
        self.assertEqual([], self.reconcile(sources(), 'usb-microphone'))
        self.assertEqual([], self.reconcile(sources(), 'bluez_input.headset'))

    def test_absent_external_preference_survives_fallback(self):
        calls = []
        self.policy.reconcile(sources(), mic.RAW, lambda *args: calls.append(args),
                              configured='usb-microphone')
        self.assertNotIn(('set-default-source', mic.VOICE), calls)

    def test_configured_source_reads_wireplumber_metadata(self):
        out = ("update: id:0 key:'default.configured.audio.source' "
               "value:'{ \"name\": \"usb-microphone\" }' type:'Spa:String:JSON'\n")
        with patch.object(mic.subprocess, "run",
                               return_value=Mock(stdout=out)):
            self.assertEqual('usb-microphone', mic.configured_source())

    def test_headset_plug_unplug(self):
        self.assertEqual([('set-default-source', mic.HEADSET)],
                         self.reconcile(sources(headset=True)))
        self.assertEqual([], self.reconcile(sources(headset=True), mic.HEADSET))
        self.assertEqual([('set-default-source', mic.VOICE)],
                         self.reconcile(sources(), mic.HEADSET))

    def test_no_virtual_or_hardware_does_not_change_selection(self):
        self.assertEqual([], self.reconcile(sources()[:1], mic.RAW))
        self.assertEqual([], self.reconcile(sources()[1:], mic.HEADSET))
