class_name ServerConfig
## Address of the backend. The original hard-codes localhost:8080; `-- --server=host:port` or the INFCUBE_SERVER
## environment variable replace it.

const DEFAULT := "localhost:8080"

static var _host := ""


static func host() -> String:
	if _host == "":
		_host = OS.get_environment("INFCUBE_SERVER")
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--server="):
				_host = arg.trim_prefix("--server=")
		if _host == "":
			_host = DEFAULT
	return _host


static func http_url() -> String:
	return "http://" + host()


static func ws_url() -> String:
	return "ws://" + host() + "/game"
