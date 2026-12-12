#pragma once

#include "TcpSocket.hpp"
#include "../../incs/Result.hpp"

#include <cstdint>
#include <deque>
#include <string>
#include <vector>

class PlainClient {
	private:
		TcpSocket						_tcp;
		std::string						_rxBuf;
		std::deque<std::vector<uint8_t>> _txQueue;
		std::size_t						_txOffset = 0;

		Result flushSendQueue() {
			while (!_txQueue.empty()) {
				const auto& front = _txQueue.front();
				IoResult io = _tcp.writeSome(front, _txOffset);
				if (io.status == NetStatus::Ok) {
					_txOffset += io.bytes;
					if (_txOffset >= front.size()) {
						_txQueue.pop_front();
						_txOffset = 0;
					}
				} else if (io.status == NetStatus::WouldBlock) {
					return Result::success();
				} else {
					return Result::failure(ErrorCode::NetworkError, io.message);
				}
			}
			return Result::success();
		}

	public:
		PlainClient() = default;
		virtual ~PlainClient() { close(); }

		PlainClient(const PlainClient&) = delete;
		PlainClient& operator=(const PlainClient&) = delete;

		Result connect(const std::string& host, int port) {
			_rxBuf.clear();
			_txQueue.clear();
			_txOffset = 0;
			return _tcp.connectTo(host, port);
		}

		Result tick(int64_t /*now_ms*/) {
			if (_tcp.isConnecting()) {
				return _tcp.pollConnect(0);
			}
			if (!_tcp.isConnected()) {
				return Result::success();
			}
			Result flushRes = flushSendQueue();
			if (!flushRes.ok()) {
				return flushRes;
			}
			std::vector<uint8_t> tmp;
			IoResult io = _tcp.readSome(tmp, 4096);
			if (io.status == NetStatus::Ok && !tmp.empty()) {
				_rxBuf.append(reinterpret_cast<const char*>(tmp.data()), tmp.size());
			} else if (io.status == NetStatus::NetworkError) {
				return Result::failure(ErrorCode::NetworkError, io.message);
			}
			return Result::success();
		}

		void close() {
			_tcp.close();
			_rxBuf.clear();
			_txQueue.clear();
			_txOffset = 0;
		}

		bool isConnected() const { return _tcp.isConnected(); }

		virtual IoResult sendText(const std::string& text) {
			IoResult res{};
			if (!_tcp.isConnected()) {
				res.status = NetStatus::InvalidState;
				res.message = "PlainClient is not connected";
				return res;
			}
			std::vector<uint8_t> bytes(text.begin(), text.end());
			_txQueue.push_back(std::move(bytes));
			Result flushRes = flushSendQueue();
			if (!flushRes.ok()) {
				res.status = NetStatus::NetworkError;
				res.message = flushRes.message;
				return res;
			}
			res.status = NetStatus::Ok;
			res.bytes = text.size();
			return res;
		}

		IoResult recvLine(std::string& outLine) {
			IoResult res{};
			auto nl = _rxBuf.find('\n');
			if (nl != std::string::npos) {
				outLine = _rxBuf.substr(0, nl);
				if (!outLine.empty() && outLine.back() == '\r') {
					outLine.pop_back();
				}
				_rxBuf.erase(0, nl + 1);
				res.status = NetStatus::Ok;
				res.bytes = outLine.size();
				return res;
			}
			if (!_tcp.isConnected()) {
				res.status = NetStatus::ConnectionClosed;
				res.message = "Connection closed";
				return res;
			}
			res.status = NetStatus::WouldBlock;
			return res;
		}
};
