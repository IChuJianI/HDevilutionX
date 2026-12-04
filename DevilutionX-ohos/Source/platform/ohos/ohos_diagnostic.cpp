// musl only exposes the aarch64 register window (pc/lr/sp) through mcontext_t
// when the GNU extensions are visible, and a crash record without them cannot
// be placed in a stack. Set before the libc headers, for this file only.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE 1
#endif

#include "platform/ohos/ohos_diagnostic.h"

#include <dlfcn.h>
#include <fcntl.h>
#include <signal.h>
#include <string.h>
#include <sys/ucontext.h>
#include <unwind.h>
#include <unistd.h>

#include <cstdint>
#include <cstdio>

namespace devilution {
namespace {

constexpr int MaxFrames = 64;
constexpr size_t SignalStackSize = 64 * 1024;

// Prepared once at install time: the handler may not call anything that
// allocates, so it only ever uses these fixed buffers.
char CrashLogPath[512];
char SignalStackMemory[SignalStackSize];
bool DiagnosticsInstalled = false;

void WriteAll(int fd, const char *data, size_t len)
{
	while (len > 0) {
		const ssize_t written = write(fd, data, len);
		if (written <= 0)
			return;
		data += written;
		len -= static_cast<size_t>(written);
	}
}

void WriteString(int fd, const char *text)
{
	WriteAll(fd, text, strlen(text));
}

void WriteNewline(int fd)
{
	WriteString(fd, "\n");
}

void WriteHex(int fd, uint64_t value)
{
	char buffer[19];
	size_t pos = sizeof(buffer) - 1;
	buffer[pos] = '\0';
	if (value == 0) {
		WriteString(fd, "0x0");
		return;
	}
	static const char Digits[] = "0123456789abcdef";
	while (value != 0 && pos > 0) {
		pos--;
		buffer[pos] = Digits[value & 0xf];
		value >>= 4;
	}
	buffer[--pos] = 'x';
	buffer[--pos] = '0';
	WriteString(fd, &buffer[pos]);
}

void WriteDecimal(int fd, int64_t value)
{
	char buffer[24];
	size_t pos = sizeof(buffer) - 1;
	buffer[pos] = '\0';
	bool negative = value < 0;
	uint64_t magnitude = negative ? -static_cast<uint64_t>(value) : static_cast<uint64_t>(value);
	do {
		pos--;
		buffer[pos] = static_cast<char>('0' + (magnitude % 10));
		magnitude /= 10;
	} while (magnitude != 0 && pos > 0);
	if (negative && pos > 0) {
		pos--;
		buffer[pos] = '-';
	}
	WriteString(fd, &buffer[pos]);
}

const char *SignalName(int signalNumber)
{
	switch (signalNumber) {
	case SIGSEGV:
		return "SIGSEGV";
	case SIGABRT:
		return "SIGABRT";
	case SIGBUS:
		return "SIGBUS";
	case SIGILL:
		return "SIGILL";
	case SIGFPE:
		return "SIGFPE";
	case SIGSYS:
		return "SIGSYS";
	default:
		return "signal";
	}
}

void WriteResolved(int fd, uint64_t address)
{
	WriteHex(fd, address);
	Dl_info info;
	memset(&info, 0, sizeof(info));
	if (address != 0 && dladdr(reinterpret_cast<void *>(static_cast<uintptr_t>(address)), &info) != 0) {
		WriteString(fd, "  ");
		if (info.dli_fname != nullptr)
			WriteString(fd, strrchr(info.dli_fname, '/') != nullptr ? strrchr(info.dli_fname, '/') + 1 : info.dli_fname);
		if (info.dli_sname != nullptr) {
			WriteString(fd, " (");
			WriteString(fd, info.dli_sname);
			WriteString(fd, "+");
			WriteHex(fd, address - static_cast<uint64_t>(reinterpret_cast<uintptr_t>(info.dli_saddr)));
			WriteString(fd, ")");
		}
	}
	WriteNewline(fd);
}

struct UnwindState {
	uint64_t Frames[MaxFrames];
	int Count;
};

_Unwind_Reason_Code TraceCallback(struct _Unwind_Context *context, void *argument)
{
	UnwindState *state = static_cast<UnwindState *>(argument);
	if (state->Count >= MaxFrames)
		return _URC_END_OF_STACK;
	const uint64_t pc = static_cast<uint64_t>(_Unwind_GetIP(context));
	if (pc == 0)
		return _URC_END_OF_STACK;
	state->Frames[state->Count++] = pc;
	return _URC_NO_REASON;
}

void HandleSignal(int signalNumber, siginfo_t *info, void *rawContext)
{
	const int fd = CrashLogPath[0] != '\0' ? open(CrashLogPath, O_WRONLY | O_CREAT | O_APPEND, 0644) : STDERR_FILENO;
	if (fd >= 0) {
		WriteString(fd, "\n=== crash ");
		WriteString(fd, SignalName(signalNumber));
		WriteString(fd, " ===\n");
		if (info != nullptr) {
			WriteString(fd, "si_code: ");
			WriteDecimal(fd, info->si_code);
			WriteString(fd, "  fault-address: ");
			WriteHex(fd, static_cast<uint64_t>(reinterpret_cast<uintptr_t>(info->si_addr)));
			WriteNewline(fd);
		}
		if (rawContext != nullptr) {
			const ucontext_t *context = static_cast<const ucontext_t *>(rawContext);
			WriteString(fd, "pc: ");
			WriteResolved(fd, static_cast<uint64_t>(context->uc_mcontext.pc));
			WriteString(fd, "lr: ");
			WriteResolved(fd, context->uc_mcontext.regs[30]);
			WriteString(fd, "sp: ");
			WriteHex(fd, static_cast<uint64_t>(context->uc_mcontext.sp));
			WriteNewline(fd);
		}
		UnwindState state;
		state.Count = 0;
		_Unwind_Backtrace(&TraceCallback, &state);
		WriteString(fd, "backtrace:\n");
		for (int i = 0; i < state.Count; i++) {
			WriteString(fd, "  #");
			WriteDecimal(fd, i);
			WriteString(fd, " ");
			WriteResolved(fd, state.Frames[i]);
		}
		if (fd != STDERR_FILENO)
			close(fd);
	}

	// Let the platform produce its own report, so the crash stays visible in its
	// tooling and the process still ends the way it would have without us.
	struct sigaction reset;
	memset(&reset, 0, sizeof(reset));
	reset.sa_handler = SIG_DFL;
	sigaction(signalNumber, &reset, nullptr);
	raise(signalNumber);
}

} // namespace

void InstallOhosDiagnostics(const std::string &prefPath)
{
	if (DiagnosticsInstalled)
		return;
	DiagnosticsInstalled = true;

	if (!prefPath.empty()) {
		// A crash of this run must be distinguishable from the last one, and
		// crash.log is the first thing read after an unexplained exit.
		std::string previous = prefPath + "crash_prev.log";
		std::string current = prefPath + "crash.log";
		::rename(current.c_str(), previous.c_str());
		size_t length = current.size();
		if (length >= sizeof(CrashLogPath))
			length = sizeof(CrashLogPath) - 1;
		memcpy(CrashLogPath, current.data(), length);
		CrashLogPath[length] = '\0';
	}

	memset(&SignalStackMemory, 0, sizeof(SignalStackMemory));
	stack_t signalStack;
	memset(&signalStack, 0, sizeof(signalStack));
	signalStack.ss_sp = SignalStackMemory;
	signalStack.ss_size = sizeof(SignalStackMemory);
	sigaltstack(&signalStack, nullptr);

	struct sigaction action;
	memset(&action, 0, sizeof(action));
	action.sa_sigaction = &HandleSignal;
	action.sa_flags = SA_SIGINFO | SA_ONSTACK;
	sigemptyset(&action.sa_mask);
	const int signals[] = { SIGSEGV, SIGABRT, SIGBUS, SIGILL, SIGFPE, SIGSYS };
	for (int signalNumber : signals)
		sigaction(signalNumber, &action, nullptr);

	if (CrashLogPath[0] != '\0') {
		// Without this line an empty file and a clean run look the same.
		const int fd = open(CrashLogPath, O_WRONLY | O_CREAT | O_APPEND, 0644);
		if (fd >= 0) {
			WriteString(fd, "\n=== diagnostics installed, handlers on "
			                 "SEGV/ABRT/BUS/ILL/FPE/SYS ===\n");
			close(fd);
		}
	}
}

} // namespace devilution
