using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Threading;

namespace BlueStar
{
    // One secondary buffer per playing cue, with independent gain and background playback.
    sealed class PcmPlayback : IDisposable
    {
        const int Riff = 0x46464952, Wave = 0x45564157, FormatChunk = 0x20746d66, DataChunk = 0x61746164;
        const int NormalCooperation = 1;
        const int SoftwareBuffer = 0x8, VolumeControl = 0x80, GlobalFocus = 0x8000, AccurateCursor = 0x10000;
        const int Playing = 1, BufferLost = 2;
        readonly byte[] samples;
        readonly WaveFormat format;
        readonly DispatcherTimer cleanup;
        readonly Output output;
        Output.Device device;
        IDirectSoundBuffer buffer;
        XAudioPlayback fallback;
        double volume = 1;
        bool routeLost;

        public PcmPlayback(byte[] wav, Output output)
        {
            this.output = output;
            using (var stream = new MemoryStream(wav, false))
            using (var reader = new BinaryReader(stream))
            {
                if (wav.Length < 12 || reader.ReadInt32() != Riff)
                    throw new InvalidDataException("Missing RIFF header.");
                long end = Math.Min(wav.Length, 8L + reader.ReadUInt32());
                if (reader.ReadInt32() != Wave) throw new InvalidDataException("Missing WAVE header.");

                int channels = 0, rate = 0, bits = 0;
                long dataOffset = 0;
                int dataLength = 0;
                while (stream.Position + 8 <= end)
                {
                    int chunk = reader.ReadInt32();
                    uint size = reader.ReadUInt32();
                    long start = stream.Position;
                    if (start + size > end) throw new InvalidDataException("Truncated WAV chunk.");
                    if (chunk == FormatChunk && size >= 16)
                    {
                        if (reader.ReadUInt16() != 1) throw new InvalidDataException("Expected integer PCM audio.");
                        channels = reader.ReadUInt16();
                        rate = reader.ReadInt32();
                        reader.ReadInt32(); // Original bytes per second.
                        reader.ReadUInt16(); // Original block alignment.
                        bits = reader.ReadUInt16();
                    }
                    else if (chunk == DataChunk)
                    {
                        dataOffset = start;
                        dataLength = (int)size;
                    }
                    stream.Position = start + size + (size & 1);
                }

                if ((channels != 1 && channels != 2) || rate < 100 || rate > 200000 ||
                    (bits != 16 && bits != 24) || dataLength == 0 || dataLength % (channels * (bits / 8)) != 0)
                    throw new InvalidDataException("Unsupported WAV format or data length.");

                format = new WaveFormat
                {
                    Tag = 1, Channels = (ushort)channels, SamplesPerSecond = rate, BitsPerSample = 16,
                    BlockAlign = (ushort)(channels * 2), BytesPerSecond = rate * channels * 2
                };
                stream.Position = dataOffset;
                if (bits == 16) samples = reader.ReadBytes(dataLength);
                else
                {
                    // Drop the least significant byte of each signed 24-bit little-endian sample.
                    samples = new byte[dataLength / 3 * 2];
                    for (int source = (int)dataOffset, i = 0; i < samples.Length; source += 3, i += 2)
                    {
                        samples[i] = wav[source + 1];
                        samples[i + 1] = wav[source + 2];
                    }
                }
            }
            cleanup = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(100) };
            cleanup.Tick += delegate { CheckPlaying(); };
        }

        public string LastError { get; private set; }

        public double Volume
        {
            get { return volume; }
            set
            {
                volume = Math.Max(0, Math.Min(1, value));
                if (buffer != null) ApplyVolume();
                if (fallback != null) fallback.SetVolume(volume);
            }
        }

        public bool IsPlaying { get { return CheckPlaying(); } }

        public bool NeedsRouteRecovery
        {
            get
            {
                if (!CheckPlaying()) return routeLost;
                return device != null && !Output.IsCurrent(device);
            }
        }

        public TimeSpan Position
        {
            get
            {
                if (fallback != null) return fallback.Position(format.SamplesPerSecond);
                int play, write;
                return buffer != null && Check(buffer.GetCurrentPosition(out play, out write), "GetCurrentPosition")
                    ? TimeSpan.FromSeconds((double)play / format.BytesPerSecond) : TimeSpan.Zero;
            }
        }

        bool Check(int result, string operation)
        {
            if (result >= 0) return true;
            LastError = operation + " failed (0x" + result.ToString("X8") + ").";
            return false;
        }

        bool ApplyVolume()
        {
            int attenuation = volume <= 0 ? -10000 : Math.Max(-10000, (int)Math.Round(2000 * Math.Log10(volume)));
            return Check(buffer.SetVolume(attenuation), "SetVolume");
        }

        bool CheckPlaying()
        {
            if (fallback != null)
            {
                if (fallback.IsPlaying) return true;
                Stop();
                return false;
            }
            if (buffer == null) return false;
            int status;
            bool lost = !Check(buffer.GetStatus(out status), "GetStatus") || (status & BufferLost) != 0;
            if (!lost && (status & Playing) != 0) return true;
            if (lost)
            {
                if ((status & BufferLost) != 0) Check(unchecked((int)0x88780096), "GetStatus");
                output.Invalidate(device);
            }
            Stop();
            routeLost = lost;
            return false;
        }

        public bool Play()
        {
            Stop();
            LastError = null;
            try
            {
                string error;
                device = output.Acquire(out error);
                LastError = error;
                if (device != null && CreateBuffer() && ApplyVolume() && Check(buffer.Play(0, 0, 0), "Play"))
                {
                    cleanup.Start();
                    return true;
                }
            }
            catch (DllNotFoundException ex) { LastError = "Windows PCM initialization failed: " + ex.Message; }
            catch (EntryPointNotFoundException ex) { LastError = "Windows PCM initialization failed: " + ex.Message; }
            catch (BadImageFormatException ex) { LastError = "Windows PCM initialization failed: " + ex.Message; }
            catch (ExternalException ex) { LastError = "Windows PCM initialization failed (0x" + ex.ErrorCode.ToString("X8") + "): " + ex.Message; }
            if (device != null) output.Invalidate(device);
            Stop();
            string primaryError = "DirectSound: " + LastError;
            fallback = new XAudioPlayback();
            try
            {
                fallback.Play(samples, format, volume);
                LastError = primaryError + " XAudio2 fallback started.";
                cleanup.Start();
                return true;
            }
            catch (ExternalException ex) { LastError = primaryError + " XAudio2 fallback failed: " + ex.Message; }
            catch (DllNotFoundException ex) { LastError = primaryError + " XAudio2 fallback failed: " + ex.Message; }
            catch (EntryPointNotFoundException ex) { LastError = primaryError + " XAudio2 fallback failed: " + ex.Message; }
            catch (BadImageFormatException ex) { LastError = primaryError + " XAudio2 fallback failed: " + ex.Message; }
            Stop();
            return false;
        }

        bool CreateBuffer()
        {
            var description = new BufferDescription
            {
                Size = Marshal.SizeOf(typeof(BufferDescription)),
                Flags = SoftwareBuffer | VolumeControl | GlobalFocus | AccurateCursor,
                BufferBytes = samples.Length,
                Format = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(WaveFormat)))
            };
            try
            {
                Marshal.StructureToPtr(format, description.Format, false);
                if (!Check(device.Native.CreateSoundBuffer(ref description, out buffer, IntPtr.Zero), "CreateSoundBuffer"))
                    return false;
            }
            finally { Marshal.FreeHGlobal(description.Format); }

            IntPtr first, second;
            int firstBytes, secondBytes;
            if (!Check(buffer.Lock(0, samples.Length, out first, out firstBytes, out second, out secondBytes, 0), "Lock"))
                return false;
            bool unlocked;
            try
            {
                Marshal.Copy(samples, 0, first, firstBytes);
                if (secondBytes > 0) Marshal.Copy(samples, firstBytes, second, secondBytes);
            }
            finally { unlocked = Check(buffer.Unlock(first, firstBytes, second, secondBytes), "Unlock"); }
            return unlocked;
        }

        public void Stop()
        {
            routeLost = false;
            cleanup.Stop();
            if (fallback != null)
            {
                fallback.Dispose();
                fallback = null;
            }
            if (buffer != null)
            {
                buffer.Stop();
                Marshal.ReleaseComObject(buffer);
                buffer = null;
            }
            if (device != null)
            {
                output.Release(device);
                device = null;
            }
        }

        public void Dispose() { Stop(); }

        internal sealed class Output : IDisposable
        {
            static readonly Guid DefaultPlayback = new Guid("DEF00000-9C6D-47ED-AAF1-4DDA8F2B5C03");
            readonly DispatcherTimer idle = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(700) };
            Device current;

            internal sealed class Device
            {
                public Guid Id;
                public IDirectSound Native;
                public int Users;
            }

            public Output()
            {
                idle.Tick += delegate { Invalidate(current); };
            }

            internal static bool IsCurrent(Device device)
            {
                Guid defaultId = DefaultPlayback, endpoint;
                return GetDeviceID(ref defaultId, out endpoint) >= 0 && device.Id == endpoint;
            }

            internal Device Acquire(out string error)
            {
                Guid defaultId = DefaultPlayback;
                Guid endpoint;
                string step = "GetDeviceID";
                int result = GetDeviceID(ref defaultId, out endpoint);
                if (result >= 0)
                {
                    if (current != null && current.Id != endpoint) Invalidate(current);
                    if (current == null)
                    {
                        step = "DirectSoundCreate";
                        IDirectSound native;
                        result = DirectSoundCreate(ref endpoint, out native, IntPtr.Zero);
                        if (result >= 0)
                        {
                            step = "SetCooperativeLevel";
                            result = native.SetCooperativeLevel(GetDesktopWindow(), NormalCooperation);
                            if (result >= 0) current = new Device { Id = endpoint, Native = native };
                            else Marshal.ReleaseComObject(native);
                        }
                    }

                    if (current != null)
                    {
                        idle.Stop();
                        current.Users++;
                        error = null;
                        return current;
                    }
                }

                else Invalidate(current);
                error = step + " failed (0x" + result.ToString("X8") + ").";
                return null;
            }

            internal void Release(Device device)
            {
                if (--device.Users != 0) return;
                if (device == current) idle.Start();
                else Marshal.ReleaseComObject(device.Native);
            }

            internal void Invalidate(Device device)
            {
                if (device == null || device != current) return;
                idle.Stop();
                current = null;
                // Let cues already on the previous endpoint finish before releasing it.
                if (device.Users == 0) Marshal.ReleaseComObject(device.Native);
            }

            public void Dispose() { Invalidate(current); }
        }

        // XAudio2 voices are native interfaces without IUnknown. Use their SDK vtable slots.
        sealed class XAudioPlayback : IDisposable
        {
            const int CreateSourceVoiceSlot = 5, CreateMasteringVoiceSlot = 7;
            const int SetVolumeSlot = 12, DestroyVoiceSlot = 18, StartSlot = 19;
            const int SubmitSourceBufferSlot = 21, GetStateSlot = 25;
            IntPtr engine, master, source;
            GCHandle pinnedSamples;
            readonly System.Diagnostics.Stopwatch elapsed = new System.Diagnostics.Stopwatch();
            double deadlineSeconds;

            public void Play(byte[] samples, WaveFormat format, double volume)
            {
                int result;
                try { result = Create29(out engine, 0, 1); }
                catch (DllNotFoundException) { result = Create28(out engine, 0, 1); }
                Verify(result, "XAudio2Create");
                Verify(Method<CreateMasteringVoice>(engine, CreateMasteringVoiceSlot)(
                    engine, out master, 0, 0, 0, IntPtr.Zero, IntPtr.Zero, 0), "CreateMasteringVoice");
                Verify(Method<CreateSourceVoice>(engine, CreateSourceVoiceSlot)(
                    engine, out source, ref format, 0, 1, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero), "CreateSourceVoice");
                Verify(SetVolume(volume), "SetVolume");
                pinnedSamples = GCHandle.Alloc(samples, GCHandleType.Pinned);
                var submitted = new SourceBuffer
                {
                    Flags = 0x40, AudioBytes = samples.Length, AudioData = pinnedSamples.AddrOfPinnedObject()
                };
                Verify(Method<SubmitSourceBuffer>(source, SubmitSourceBufferSlot)(
                    source, ref submitted, IntPtr.Zero), "SubmitSourceBuffer");
                Verify(Method<StartVoice>(source, StartSlot)(source, 0, 0), "Start");
                // An invalidated engine can stop consuming buffers without clearing its queue.
                deadlineSeconds = (double)samples.Length / format.BytesPerSecond + 1;
                elapsed.Start();
            }

            public int SetVolume(double volume)
            {
                return Method<SetVoiceVolume>(source, SetVolumeSlot)(source, (float)volume, 0);
            }

            VoiceState State()
            {
                VoiceState state;
                Method<GetVoiceState>(source, GetStateSlot)(source, out state, 0);
                return state;
            }

            public bool IsPlaying { get { return elapsed.Elapsed.TotalSeconds < deadlineSeconds && State().BuffersQueued != 0; } }

            public bool Stalled { get { return elapsed.Elapsed.TotalSeconds >= deadlineSeconds && State().BuffersQueued != 0; } }

            public TimeSpan Position(int samplesPerSecond)
            {
                return TimeSpan.FromSeconds((double)State().SamplesPlayed / samplesPerSecond);
            }

            public void Dispose()
            {
                if (source != IntPtr.Zero) Method<DestroyVoice>(source, DestroyVoiceSlot)(source);
                if (pinnedSamples.IsAllocated) pinnedSamples.Free();
                if (master != IntPtr.Zero) Method<DestroyVoice>(master, DestroyVoiceSlot)(master);
                if (engine != IntPtr.Zero) Marshal.Release(engine);
            }

            static T Method<T>(IntPtr instance, int slot) where T : class
            {
                IntPtr address = Marshal.ReadIntPtr(Marshal.ReadIntPtr(instance), slot * IntPtr.Size);
                return Marshal.GetDelegateForFunctionPointer(address, typeof(T)) as T;
            }

            static void Verify(int result, string operation)
            {
                if (result < 0)
                    throw new COMException(operation + " failed (0x" + result.ToString("X8") + ").", result);
            }

            [StructLayout(LayoutKind.Sequential, Pack = 1)]
            struct SourceBuffer
            {
                public int Flags, AudioBytes;
                public IntPtr AudioData;
                public int PlayBegin, PlayLength, LoopBegin, LoopLength, LoopCount;
                public IntPtr Context;
            }

            [StructLayout(LayoutKind.Sequential, Pack = 1)]
            struct VoiceState
            {
                public IntPtr Context;
                public int BuffersQueued;
                public ulong SamplesPlayed;
            }

            [DllImport("xaudio2_9.dll", EntryPoint = "XAudio2Create", ExactSpelling = true)]
            static extern int Create29(out IntPtr engine, int flags, int processor);

            [DllImport("xaudio2_8.dll", EntryPoint = "XAudio2Create", ExactSpelling = true)]
            static extern int Create28(out IntPtr engine, int flags, int processor);

            [UnmanagedFunctionPointer(CallingConvention.StdCall)]
            delegate int CreateMasteringVoice(IntPtr engine, out IntPtr voice, int channels, int rate,
                int flags, IntPtr device, IntPtr effects, int category);
            [UnmanagedFunctionPointer(CallingConvention.StdCall)]
            delegate int CreateSourceVoice(IntPtr engine, out IntPtr voice, ref WaveFormat format,
                int flags, float maxRatio, IntPtr callback, IntPtr sends, IntPtr effects);
            [UnmanagedFunctionPointer(CallingConvention.StdCall)]
            delegate int SetVoiceVolume(IntPtr voice, float volume, int operationSet);
            [UnmanagedFunctionPointer(CallingConvention.StdCall)]
            delegate int SubmitSourceBuffer(IntPtr voice, ref SourceBuffer buffer, IntPtr wma);
            [UnmanagedFunctionPointer(CallingConvention.StdCall)]
            delegate int StartVoice(IntPtr voice, int flags, int operationSet);
            [UnmanagedFunctionPointer(CallingConvention.StdCall)]
            delegate void GetVoiceState(IntPtr voice, out VoiceState state, int flags);
            [UnmanagedFunctionPointer(CallingConvention.StdCall)]
            delegate void DestroyVoice(IntPtr voice);
        }

        [StructLayout(LayoutKind.Sequential, Pack = 2)]
        struct WaveFormat
        {
            public ushort Tag, Channels;
            public int SamplesPerSecond, BytesPerSecond;
            public ushort BlockAlign, BitsPerSample, ExtraBytes;
        }

        [StructLayout(LayoutKind.Sequential)]
        internal struct BufferDescription
        {
            public int Size, Flags, BufferBytes, Reserved;
            public IntPtr Format;
            public Guid Algorithm;
        }

        [DllImport("dsound.dll", ExactSpelling = true)]
        static extern int DirectSoundCreate(ref Guid deviceId, out IDirectSound result, IntPtr outer);

        [DllImport("dsound.dll", ExactSpelling = true)]
        static extern int GetDeviceID(ref Guid source, out Guid endpoint);

        [DllImport("user32.dll", ExactSpelling = true)]
        static extern IntPtr GetDesktopWindow();

        // Unused entries below preserve the native COM vtable order.
        [ComImport, Guid("279AFA83-4981-11CE-A521-0020AF0BE560"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        internal interface IDirectSound
        {
            [PreserveSig] int CreateSoundBuffer(ref BufferDescription description, out IDirectSoundBuffer result, IntPtr outer);
            void GetCaps();
            void DuplicateSoundBuffer();
            [PreserveSig] int SetCooperativeLevel(IntPtr window, int level);
        }

        [ComImport, Guid("279AFA85-4981-11CE-A521-0020AF0BE560"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        internal interface IDirectSoundBuffer
        {
            void GetCaps();
            [PreserveSig] int GetCurrentPosition(out int play, out int write);
            void GetFormat();
            void GetVolume();
            void GetPan();
            void GetFrequency();
            [PreserveSig] int GetStatus(out int status);
            void Initialize();
            [PreserveSig] int Lock(int offset, int bytes, out IntPtr first, out int firstBytes,
                                   out IntPtr second, out int secondBytes, int flags);
            [PreserveSig] int Play(int reserved, int priority, int flags);
            void SetCurrentPosition();
            void SetFormat();
            [PreserveSig] int SetVolume(int attenuation);
            void SetPan();
            void SetFrequency();
            [PreserveSig] int Stop();
            [PreserveSig] int Unlock(IntPtr first, int firstBytes, IntPtr second, int secondBytes);
        }
    }
}
