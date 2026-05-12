use std::error::Error;

use futures_util::{SinkExt, StreamExt};
use tokio_tungstenite::connect_async;
use tokio_tungstenite::tungstenite::Message;

type SmokeResult<T> = Result<T, Box<dyn Error + Send + Sync + 'static>>;

#[tokio::main]
async fn main() -> SmokeResult<()> {
    let url = std::env::args().nth(1).ok_or("missing URL argument")?;
    let (mut websocket, _response) = connect_async(url).await?;
    websocket.send(Message::Text("hi".into())).await?;
    let Some(message) = websocket.next().await else {
        return Err("websocket closed before response".into());
    };
    match message? {
        Message::Text(text) => {
            println!("text={text}");
            Ok(())
        }
        other => Err(format!("unexpected websocket message: {other:?}").into()),
    }
}
